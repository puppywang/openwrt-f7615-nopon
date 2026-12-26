'use strict';
'require view';
'require fs';
'require ui';

const file = '/tmp/f7615-upgrade.bin';
const invoke = async (command) => {
	const result = await fs.exec('/usr/sbin/f7615-upgrade', [command]);
	if (result.code !== 0)
		throw new Error(result.stderr || _('Firmware check failed'));
	return result.stdout.trim();
};

return view.extend({
	load() { return invoke('status'); },
	render(status) {
		const [slot, mode] = status.split(' ');
		const stable = mode === 'stable', trial = mode === 'trial';
		const disabled = !L.hasViewPermission();
		const states = {
			'check-only': _('This boot layout supports package verification only. Flashing is disabled.'),
			stable: _('Only the inactive slot will be replaced. Configuration is shared between slots.'),
			pending: _('A trial is scheduled for the next boot.'),
			trial: _('Check connectivity and confirm within five minutes of boot. Otherwise the router will restart with the previous system.'),
			confirmed: _('Confirmed. Reboot normally before the next upgrade.')
		};
		const report = E('pre', { 'style': 'white-space:pre-wrap;overflow-wrap:anywhere', 'hidden': '' });
		const action = (title, fn) => E('button', {
			'class': 'btn cbi-button-action', 'disabled': disabled || null,
			'click': ui.createHandlerFn(this, fn)
		}, title);
		const close = async () => {
			ui.hideModal();
			await fs.remove(file).catch(() => {});
		};
		const upload = action(_('Upload and verify'), async () => {
			report.hidden = true;
			await ui.uploadFile(file);
			try {
				const result = await invoke('check');
				report.textContent = _('Signature and device match') + '\n' + result;
				report.hidden = false;
				if (!stable || !result.endsWith('\n' + status)) return;
				ui.showModal(_('Start a one-time trial?'), [
					E('p', {}, _('The inactive slot will be erased. Reconnect after reboot and confirm within five minutes.')),
					E('pre', { 'style': 'white-space:pre-wrap;overflow-wrap:anywhere' }, result),
					E('div', { 'class': 'right' }, [
						action(_('Cancel'), close), ' ',
						action(_('Write and restart'), async () => {
							ui.showModal(_('Writing firmware'), [E('p', { 'class': 'spinning' }, _('Do not interrupt power.'))]);
							try {
								await invoke('install');
								ui.awaitReconnect(window.location.host);
							} catch (e) { await close(); throw e; }
						})
					])
				]);
			} catch (e) {
				await fs.remove(file).catch(() => {});
				throw e;
			} finally {
				if (!stable) await fs.remove(file).catch(() => {});
			}
		});
		const nodes = [
			E('h2', {}, _('F7615 Firmware')),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, /^[AB]$/.test(slot) ? _('Running slot %s').format(slot) : _('Current boot layout')),
				E('p', {}, states[mode] || _('Unexpected partition or boot state. Flashing is blocked.')),
				E('p', {}, _('Use the signed F7615UV3b .bin package built with this unit’s EEPROM.')),
				report
			])
		];
		if (trial) nodes.push(action(_('Confirm this system'), async () => {
			await invoke('confirm');
			window.location.reload();
		}));
		else if (stable || mode === 'check-only') nodes.push(upload);
		return E('div', {}, nodes);
	},
	handleSave: null, handleSaveApply: null, handleReset: null
});
