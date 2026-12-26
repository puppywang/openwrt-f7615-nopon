// SPDX-License-Identifier: GPL-2.0-only
// Run the actual LuCI view with stubbed DOM and rpcd calls, without router credentials.
'use strict';
const assert = require('node:assert/strict');
const text = require('node:fs').readFileSync(__dirname + '/files/www/luci-static/resources/view/system/f7615-upgrade.js', 'utf8');
const page = new Function('view', 'L', 'fs', 'ui', '_', 'E', 'window', text);
String.prototype.format = function(value) { return this.replace('%s', value); };
const E = (tag, attr, children) => ({ tag, attr, children });
const find = (node, title) => {
	if (!node) return null;
	if (node.tag === 'button' && node.children === title) return node;
	const children = Array.isArray(node) ? node : node.children;
	return Array.isArray(children) ? children.map(c => find(c, title)).find(Boolean) : null;
};

async function test(status, readOnly = false, failCheck = false) {
	const calls = [];
	let modal = null;
	const fs = {
		exec: async (path, [cmd]) => {
			assert.equal(path, '/usr/sbin/f7615-upgrade');
			calls.push(cmd);
			if (cmd === 'check' && failCheck) return { code: 1, stderr: 'bad signature' };
			return { code: 0, stdout: cmd === 'check' ? 'verified hash\n' + status : status };
		},
		remove: async path => { assert.equal(path, '/tmp/f7615-upgrade.bin'); calls.push('removed'); }
	};
	const ui = {
		createHandlerFn: (_, fn) => fn,
		uploadFile: async path => assert.equal(path, '/tmp/f7615-upgrade.bin'),
		showModal: (_, content) => { modal = content; },
		hideModal: () => { modal = null; },
		awaitReconnect: () => calls.push('reconnect')
	};
	const app = page({extend: x => x}, {hasViewPermission: () => !readOnly}, fs, ui,
		x => x, E, {location: {reload: () => calls.push('reload')}});
	const root = app.render(await app.load());
	const upload = find(root, 'Upload and verify'), confirm = find(root, 'Confirm this system');
	assert.equal(!!confirm, status.endsWith(' trial'));
	assert.equal(!!upload, / (check-only|stable)$/.test(status));
	if (readOnly) {
		assert.equal(upload.attr.disabled, true);
	} else if (confirm) {
		await confirm.attr.click();
		assert.deepEqual(calls, ['status', 'confirm', 'reload']);
	} else if (upload) {
		if (failCheck) {
			await assert.rejects(upload.attr.click, /bad signature/);
			assert.equal(modal, null);
		} else {
			await upload.attr.click();
			if (status.endsWith(' stable')) {
				assert.deepEqual(calls, ['status', 'check']);
				await find(modal, 'Write and restart').attr.click();
				assert.deepEqual(calls, ['status', 'check', 'install', 'reconnect']);
			} else {
				assert.equal(modal, null);
				assert.deepEqual(calls, ['status', 'check', 'removed']);
			}
		}
	}
}
(async () => {
	for (const state of ['legacy check-only','A stable','B trial','A confirmed','B pending','unknown blocked','A fault'])
		await test(state);
	await test('B stable', true);
	await test('A stable', false, true);
	console.log('PASS LuCI preview, confirmation, install, read-only, pending, fault and invalid upload');
})().catch(e => { console.error(e); process.exitCode = 1; });
