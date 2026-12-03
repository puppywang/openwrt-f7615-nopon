// SPDX-License-Identifier: GPL-2.0-only
/* Three internal copper MACs share the F7615's IDM DMA rings with UNI4. */
#include <linux/etherdevice.h>
#include <linux/iopoll.h>
#include <linux/module.h>
#include <linux/of_mdio.h>
#include <linux/phy.h>
#include <linux/rtnetlink.h>
#include "zx279133.h"

struct f7615_smac {
	struct zx279133_lan_netdev_priv common;
	struct zx279133_eth *eth;
	struct phy_device *phy;
	unsigned int index;
	bool active, loop;
	int saved_bmcr, saved_energy;
};

static void f7615_smac_config(struct net_device *dev, bool up, int speed, int duplex)
{
	struct f7615_smac *s = netdev_priv(dev);
	struct zx279133_eth *eth = s->eth;
	void __iomem *mac = eth->base + ((s->index + 1) << 18);
	void __iomem *send = eth->base + 0x34000 + 4 * (172 + s->index);
	void __iomem *sopc_duplex = eth->base + 0x343f0;
	void __iomem *reset = eth->base + 0x2c0004;
	void __iomem *gate = eth->base + 0xb8;
	void __iomem *ready = eth->base + 0x34000 + 4 * (165 + s->index);
	u32 cfg = 0xba2200, mask = BIT(s->index), saved_gate, status;

	mutex_lock(&eth->xmac_lock);
	writel(0, send);
	if (!up) {
		writel(readl(mac) & ~3, mac);
		goto out;
	}
	if (speed != SPEED_1000)
		cfg |= BIT(15);
	if (speed == SPEED_100)
		cfg |= BIT(14);
	if (duplex != DUPLEX_FULL)
		cfg &= ~BIT(13);
	/* Stock nppt_smac_init resets this MAC before enabling its SOPC sender.
	 * This restores the start/end-of-frame handshake after a stopped link.
	 */
	saved_gate = readl(gate) & BIT(4);
	if (saved_gate)
		writel(readl(gate) & ~BIT(4), gate);
	writel(0xba2203, mac);
	writel(readl(reset) & ~mask, reset);
	usleep_range(1718, 2200);
	writel(readl(reset) | mask, reset);
	writel(cfg, mac);
	writel(0x3fff, mac + 4);
	writel(0x80000001, mac + 8);
	writel(0x11200, mac + 0xe0);
	writel(readl(mac + 0xb00) | BIT(9), mac + 0xb00);
	writel(readl(mac + 0xd00) | BIT(1), mac + 0xd00);
	writel(readl(mac + 0xd30) | BIT(5), mac + 0xd30);
	writel((readl(sopc_duplex) & ~BIT(s->index)) |
	       (duplex == DUPLEX_FULL ? 0 : BIT(s->index)), sopc_duplex);
	readl_poll_timeout(ready, status, status & 1, 1000, 43000);
	usleep_range(4295, 4700);
	writel(1, send);
	writel(cfg | 3, mac);
	if (saved_gate)
		writel(readl(gate) | BIT(4), gate);
out:
	mutex_unlock(&eth->xmac_lock);
}

static void f7615_adjust_link(struct net_device *dev)
{
	struct f7615_smac *s = netdev_priv(dev);
	struct phy_device *phy = dev->phydev;

	if (!READ_ONCE(s->active) || READ_ONCE(s->loop) || !phy)
		return;
	f7615_smac_config(dev, phy->link, phy->speed, phy->duplex);
}

/* The PHY-local 100BASE-TX loop was verified on all three unconnected ports. */
static int f7615_set_loop(struct net_device *dev, bool enable, bool restart_phy)
{
	struct f7615_smac *s = netdev_priv(dev);
	struct phy_device *phy = s->phy;
	int r, ret = 0;

	if (enable == s->loop)
		return 0;
	if (!enable)
		goto restore;
	if (phy->link)
		return -EBUSY;
	WRITE_ONCE(s->loop, true);
	phy_stop(phy);
	s->saved_bmcr = phy_read(phy, MII_BMCR);
	s->saved_energy = phy_read(phy, 21);
	if (phy_read(phy, 30) != 0 || s->saved_bmcr < 0 ||
	    s->saved_energy < 0 || s->saved_energy == 0xffff) {
		ret = -EIO;
		goto restart;
	}
	ret = phy_write(phy, 21, s->saved_energy & ~BIT(3));
	if (!ret)
		ret = phy_write(phy, MII_BMCR, BMCR_SPEED100 | BMCR_FULLDPLX | BMCR_LOOPBACK);
	if (ret)
		goto restore;
	f7615_smac_config(dev, true, SPEED_100, DUPLEX_FULL);
	netif_carrier_on(dev);
	return 0;
restore:
	netif_carrier_off(dev);
	f7615_smac_config(dev, false, 0, 0);
	r = phy_write(phy, MII_BMCR, s->saved_bmcr);
	if (!ret)
		ret = r;
	r = phy_write(phy, 21, s->saved_energy);
	if (!ret)
		ret = r;
restart:
	WRITE_ONCE(s->loop, false);
	if (restart_phy)
		phy_start(phy);
	return ret;
}

static int f7615_open(struct net_device *dev)
{
	struct f7615_smac *s = netdev_priv(dev);
	unsigned long user = BIT(s->index + 1);
	void __iomem *mode = s->eth->base + 4 * (s->index + 5);
	int ret;

	ret = zx279133_port_datapath_get(s->eth, user);
	if (ret)
		return ret;
	ret = phy_connect_direct(dev, s->phy, f7615_adjust_link, PHY_INTERFACE_MODE_INTERNAL);
	if (ret)
		goto put;
	mutex_lock(&s->eth->xmac_lock);
	writel(readl(mode) & ~GENMASK(25, 23), mode);
	mutex_unlock(&s->eth->xmac_lock);
	WRITE_ONCE(s->active, true);
	f7615_smac_config(dev, false, 0, 0);
	netif_carrier_off(dev);
	phy_start(s->phy);
	if (dev->features & NETIF_F_LOOPBACK) {
		ret = f7615_set_loop(dev, true, true);
		if (ret) {
			WRITE_ONCE(s->active, false);
			phy_stop(s->phy);
			phy_disconnect(s->phy);
			goto put;
		}
	}
	netif_tx_start_all_queues(dev);
	return 0;
put:
	zx279133_port_datapath_put(s->eth, user, dev);
	return ret;
}

static int f7615_stop(struct net_device *dev)
{
	struct f7615_smac *s = netdev_priv(dev);
	WRITE_ONCE(s->active, false);
	netif_tx_disable(dev);
	if (s->loop) {
		if (f7615_set_loop(dev, false, false))
			netdev_warn(dev, "could not restore PHY after loopback\n");
	} else {
		phy_stop(s->phy);
	}
	phy_disconnect(s->phy);
	netif_carrier_off(dev);
	f7615_smac_config(dev, false, 0, 0);
	zx279133_port_datapath_put(s->eth, BIT(s->index + 1), dev);
	return 0;
}

static netdev_tx_t f7615_xmit(struct sk_buff *skb, struct net_device *dev)
{
	struct f7615_smac *s = netdev_priv(dev);
	if (unlikely(!READ_ONCE(s->active) || READ_ONCE(s->eth->tx_stopping)))
		return NETDEV_TX_BUSY;
	return zx279133_smac_xmit(skb, s->eth->ndev, dev);
}

static int f7615_features(struct net_device *dev, netdev_features_t features)
{
	struct f7615_smac *s = netdev_priv(dev);
	if (!s->active || !((features ^ dev->features) & NETIF_F_LOOPBACK))
		return 0;
	return f7615_set_loop(dev, features & NETIF_F_LOOPBACK, true);
}

static void f7615_stats(struct net_device *dev, struct rtnl_link_stats64 *stats)
{
	struct f7615_smac *s = netdev_priv(dev);
	zx279133_fill_netdev_stats64(dev, &s->common.stats, stats);
}

static const struct net_device_ops smac_ops = {
	.ndo_open = f7615_open, .ndo_stop = f7615_stop, .ndo_start_xmit = f7615_xmit,
	.ndo_get_stats64 = f7615_stats, .ndo_set_features = f7615_features,
	.ndo_set_mac_address = eth_mac_addr, .ndo_validate_addr = eth_validate_addr,
	.ndo_eth_ioctl = phy_do_ioctl_running,
};
static const struct ethtool_ops smac_ethtool = {
	.get_link = ethtool_op_get_link,
	.get_link_ksettings = phy_ethtool_get_link_ksettings,
	.set_link_ksettings = phy_ethtool_set_link_ksettings,
	.nway_reset = phy_ethtool_nway_reset,
};

static void f7615_unregister(void *arg)
{
	struct net_device *dev = arg;
	struct f7615_smac *s = netdev_priv(dev);
	RCU_INIT_POINTER(s->eth->smacs[s->index - 1], NULL);
	synchronize_net();
	unregister_netdev(dev);
	put_device(&s->phy->mdio.dev);
}

static void f7615_port_addr(u8 *out, const u8 *parent, unsigned int index)
{
	ether_addr_copy(out, parent);
	out[0] |= 2;
	out[ETH_ALEN - 1] += index;
}

void zx279133_smac_parent_addr(struct zx279133_eth *eth, const u8 *old)
{
	unsigned int i;

	for (i = 0; i < ARRAY_SIZE(eth->smacs); i++) {
		struct net_device *dev = rtnl_dereference(eth->smacs[i]);
		struct sockaddr_storage sa = {};
		u8 prior[ETH_ALEN];

		f7615_port_addr(prior, old, i + 1);
		if (!dev || !ether_addr_equal(dev->dev_addr, prior))
			continue;
		sa.ss_family = dev->type;
		f7615_port_addr(sa.__data, eth->ndev->dev_addr, i + 1);
		if (dev_set_mac_address(dev, &sa, NULL))
			netdev_warn(dev, "could not inherit updated parent MAC address\n");
	}
}

void zx279133_smac_tx_state(struct zx279133_eth *eth, int queue, bool enable)
{
	unsigned int i;

	rcu_read_lock();
	for (i = 0; i < ARRAY_SIZE(eth->smacs); i++) {
		struct net_device *dev = rcu_dereference(eth->smacs[i]);
		struct f7615_smac *s;

		if (!dev || !netif_running(dev))
			continue;
		s = netdev_priv(dev);
		if (!enable)
			netif_tx_disable(dev);
		else if (READ_ONCE(s->active)) {
			if (queue < 0)
				netif_tx_wake_all_queues(dev);
			else if (__netif_subqueue_stopped(dev, queue))
				netif_wake_subqueue(dev, queue);
		}
	}
	rcu_read_unlock();
}

void zx279133_smac_shutdown(struct zx279133_eth *eth)
{
	unsigned int i;

	mutex_lock(&eth->xmac_lock);
	rcu_read_lock();
	for (i = 0; i < ARRAY_SIZE(eth->smacs); i++) {
		struct net_device *dev = rcu_dereference(eth->smacs[i]);
		void __iomem *mac = eth->base + ((i + 2) << 18);
		struct f7615_smac *s;

		if (!dev)
			continue;
		s = netdev_priv(dev);
		WRITE_ONCE(s->active, false);
		writel(0, eth->base + 0x34000 + 4 * (173 + i));
		writel(readl(mac) & ~3, mac);
	}
	rcu_read_unlock();
	mutex_unlock(&eth->xmac_lock);
}

int zx279133_smac_register(struct zx279133_eth *eth)
{
	struct device *parent = eth->dev;
	unsigned int i;
	int ret;

	if (!eth->port->direct || !of_property_present(parent->of_node, "zte,internal-phys"))
		return 0;
	if (of_count_phandle_with_args(parent->of_node, "zte,internal-phys", NULL) != 3)
		return -EINVAL;
	for (i = 0; i < ARRAY_SIZE(eth->smacs); i++) {
		struct net_device *dev;
		struct f7615_smac *s;
		struct device_node *np;
		u8 addr[ETH_ALEN];

		dev = devm_alloc_etherdev_mqs(parent, sizeof(*s), ZX279133_CPU_TX_QUEUES,
					     ZX279133_CPU_RX_QUEUES);
		if (!dev)
			return -ENOMEM;
		s = netdev_priv(dev);
		s->eth = eth;
		s->index = i + 1;
		s->common.idm_port = i + 2;
		np = of_parse_phandle(parent->of_node, "zte,internal-phys", i);
		s->phy = of_phy_find_device(np);
		of_node_put(np);
		if (!s->phy)
			return -EPROBE_DEFER;
		if (s->phy->phy_id != 0x84b95032) {
			ret = -ENODEV;
			goto put_phy;
		}
		SET_NETDEV_DEV(dev, parent);
		snprintf(dev->name, IFNAMSIZ, "lan%u", s->index);
		dev->netdev_ops = &smac_ops;
		dev->ethtool_ops = &smac_ethtool;
		dev->hw_features |= NETIF_F_LOOPBACK;
		dev->max_mtu = ETH_DATA_LEN;
		dev->tstats = devm_netdev_alloc_pcpu_stats(parent, struct pcpu_sw_netstats);
		if (!dev->tstats) {
			ret = -ENOMEM;
			goto put_phy;
		}
		dev->priv_flags |= IFF_LIVE_ADDR_CHANGE;
		f7615_port_addr(addr, eth->ndev->dev_addr, s->index);
		eth_hw_addr_set(dev, addr);
		netif_carrier_off(dev);
		ret = register_netdev(dev);
		if (ret)
			goto put_phy;
		rcu_assign_pointer(eth->smacs[i], dev);
		ret = devm_add_action_or_reset(parent, f7615_unregister, dev);
		if (ret)
			return ret;
		continue;
put_phy:
		put_device(&s->phy->mdio.dev);
		return ret;
	}
	WRITE_ONCE(eth->smac_enabled, true);
	return 0;
}
