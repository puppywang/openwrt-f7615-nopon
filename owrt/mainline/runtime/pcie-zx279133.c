// SPDX-License-Identifier: GPL-2.0-only
/* ZX279133 dual independent x1 DesignWare root ports and their shared PHY. */
#include <linux/delay.h>
#include <linux/iopoll.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/phy/phy.h>
#include <linux/platform_device.h>
#include <linux/reset.h>

#include "pcie-designware.h"

struct zx_pcie_phy {
	void __iomem *base;
	void __iomem *gates;
	void __iomem *status;
	struct reset_control *reset;
};

/* Factory independent-lane sequence, in hardware write order. */
static const struct {
	u16 offset;
	u32 value;
} zx_x1_settings[] = {
	{ 0x000, 0xfffff0f0 }, { 0x174, 0x00752752 }, { 0x338, 0x00752752 },
	{ 0x17c, 0x00643643 }, { 0x340, 0x00643643 }, { 0x11c, 0x60000d10 },
	{ 0x0a4, 0x183e0000 }, { 0x0b4, 0x0000d009 }, { 0x15c, 0x07d55000 },
	{ 0x160, 0x030e3f00 }, { 0x168, 0x102a5880 }, { 0x16c, 0x0000000b },
	{ 0x180, 0x01970377 }, { 0x184, 0x00190287 }, { 0x188, 0x00190028 },
	{ 0x2e0, 0x60000d10 }, { 0x2e4, 0x08330100 }, { 0x264, 0x183e0000 },
	{ 0x274, 0x0000d009 }, { 0x320, 0x07d55000 }, { 0x324, 0x030e3f00 },
	{ 0x32c, 0x102a5880 }, { 0x330, 0x0000000b }, { 0x344, 0x01970377 },
	{ 0x348, 0x00190287 }, { 0x34c, 0x00190028 }, { 0x124, 0x00c21407 },
	{ 0x11c, 0x60000d00 }, { 0x128, 0x017c0010 }, { 0x2e8, 0x00c21407 },
	{ 0x2e0, 0x60000d00 }, { 0x2ec, 0x017c0010 },
};

static int zx_phy_init(struct phy *phy)
{
	struct zx_pcie_phy *zx = phy_get_drvdata(phy);
	u32 gate0 = readl(zx->gates), gate1 = readl(zx->gates + 8), val;
	int i, ret;

	writel(gate0 & ~BIT(0), zx->gates);
	writel(gate1 & ~BIT(0), zx->gates + 8);
	ret = reset_control_assert(zx->reset);
	if (ret)
		goto restore;
	usleep_range(1000, 1500);
	ret = reset_control_deassert(zx->reset);
	if (ret)
		goto restore;
	for (i = 0; i < ARRAY_SIZE(zx_x1_settings); i++)
		writel(zx_x1_settings[i].value, zx->base + zx_x1_settings[i].offset);
	writel(readl(zx->base) | 0x808, zx->base);
	msleep(10);
	writel(readl(zx->base) | 0x707, zx->base);
	msleep(500);
	ret = readl_poll_timeout(zx->status, val, !(val & BIT(14)), 1000, 1000000);
	if (ret)
		goto restore;
	writel(gate0 | BIT(0), zx->gates);
	writel(gate1 | BIT(0), zx->gates + 8);
	return 0;
restore:
	writel(gate0, zx->gates);
	writel(gate1, zx->gates + 8);
	return dev_err_probe(&phy->dev, ret, "PCIe PHY initialization failed\n");
}

static const struct phy_ops zx_phy_ops = {
	.init = zx_phy_init,
	.owner = THIS_MODULE,
};

static int zx_phy_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct phy_provider *provider;
	struct zx_pcie_phy *zx;
	struct phy *phy;

	zx = devm_kzalloc(dev, sizeof(*zx), GFP_KERNEL);
	if (!zx)
		return -ENOMEM;
	zx->base = devm_platform_ioremap_resource_byname(pdev, "phy");
	if (IS_ERR(zx->base))
		return PTR_ERR(zx->base);
	zx->gates = devm_platform_ioremap_resource_byname(pdev, "gates");
	if (IS_ERR(zx->gates))
		return PTR_ERR(zx->gates);
	zx->status = devm_platform_ioremap_resource_byname(pdev, "status");
	if (IS_ERR(zx->status))
		return PTR_ERR(zx->status);
	zx->reset = devm_reset_control_get_exclusive(dev, NULL);
	if (IS_ERR(zx->reset))
		return dev_err_probe(dev, PTR_ERR(zx->reset), "PCIe PHY reset\n");
	phy = devm_phy_create(dev, NULL, &zx_phy_ops);
	if (IS_ERR(phy))
		return PTR_ERR(phy);
	phy_set_drvdata(phy, zx);
	provider = devm_of_phy_provider_register(dev, of_phy_simple_xlate);
	return PTR_ERR_OR_ZERO(provider);
}

struct zx_pcie {
	struct dw_pcie dw;
	void __iomem *ltssm;
	void __iomem *link;
	struct phy *phy;
};

static int zx_start_link(struct dw_pcie *dw)
{
	struct zx_pcie *zx = container_of(dw, struct zx_pcie, dw);

	writel(readl(zx->ltssm) | BIT(11), zx->ltssm);
	return 0;
}

static void zx_stop_link(struct dw_pcie *dw)
{
	struct zx_pcie *zx = container_of(dw, struct zx_pcie, dw);

	writel(readl(zx->ltssm) & ~BIT(11), zx->ltssm);
}

static bool zx_link_up(struct dw_pcie *dw)
{
	struct zx_pcie *zx = container_of(dw, struct zx_pcie, dw);

	return readl(zx->link) & BIT(0);
}

static int zx_host_init(struct dw_pcie_rp *pp)
{
	struct zx_pcie *zx = container_of(to_dw_pcie_from_pp(pp), struct zx_pcie, dw);

	return phy_init(zx->phy);
}

static void zx_host_deinit(struct dw_pcie_rp *pp)
{
	struct zx_pcie *zx = container_of(to_dw_pcie_from_pp(pp), struct zx_pcie, dw);

	phy_exit(zx->phy);
}

static int zx_external_msi(struct dw_pcie_rp *pp)
{
	/* This SoC has an external MSI router. This port uses wired INTx. */
	return 0;
}

static const struct dw_pcie_ops zx_dw_ops = {
	.start_link = zx_start_link,
	.stop_link = zx_stop_link,
	.link_up = zx_link_up,
};

static const struct dw_pcie_host_ops zx_host_ops = {
	.init = zx_host_init,
	.deinit = zx_host_deinit,
	.msi_init = zx_external_msi,
};

static int zx_host_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct zx_pcie *zx;

	zx = devm_kzalloc(dev, sizeof(*zx), GFP_KERNEL);
	if (!zx)
		return -ENOMEM;
	zx->ltssm = devm_platform_ioremap_resource_byname(pdev, "ltssm");
	if (IS_ERR(zx->ltssm))
		return PTR_ERR(zx->ltssm);
	zx->link = devm_platform_ioremap_resource_byname(pdev, "link");
	if (IS_ERR(zx->link))
		return PTR_ERR(zx->link);
	zx->phy = devm_phy_get(dev, "pcie");
	if (IS_ERR(zx->phy))
		return dev_err_probe(dev, PTR_ERR(zx->phy), "shared PCIe PHY\n");
	zx->dw.dev = dev;
	zx->dw.ops = &zx_dw_ops;
	zx->dw.pp.ops = &zx_host_ops;
	platform_set_drvdata(pdev, zx);
	return dw_pcie_host_init(&zx->dw.pp);
}

static void zx_host_remove(struct platform_device *pdev)
{
	struct zx_pcie *zx = platform_get_drvdata(pdev);

	dw_pcie_host_deinit(&zx->dw.pp);
}

static const struct of_device_id zx_phy_match[] = {
	{ .compatible = "zte,zx279133-pcie-phy" }, {}
};
static const struct of_device_id zx_host_match[] = {
	{ .compatible = "zte,zx279133-pcie" }, {}
};

static struct platform_driver zx_phy_driver = {
	.probe = zx_phy_probe,
	.driver = { .name = "zx279133-pcie-phy", .of_match_table = zx_phy_match },
};
static struct platform_driver zx_host_driver = {
	.probe = zx_host_probe,
	.remove = zx_host_remove,
	.driver = { .name = "zx279133-pcie", .of_match_table = zx_host_match },
};
builtin_platform_driver(zx_phy_driver);
builtin_platform_driver(zx_host_driver);
