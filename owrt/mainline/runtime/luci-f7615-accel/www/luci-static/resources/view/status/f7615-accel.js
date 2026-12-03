'use strict';
'require view';
'require rpc';
'require ui';

var status = rpc.declare({ object: 'f7615.accel', method: 'status', reject: true });
var flows = rpc.declare({ object: 'f7615.accel', method: 'flows', reject: true });
var setAdmission = rpc.declare({
	object: 'f7615.accel', method: 'setAdmission', params: [ 'enabled' ], reject: true
});

function table(headers, rows) {
	return E('table', { 'class': 'table' }, [
		E('tr', { 'class': 'tr table-titles' }, headers.map(function(h) {
			return E('th', { 'class': 'th' }, h);
		}))
	].concat(rows.map(function(row) {
		return E('tr', { 'class': 'tr' }, row.map(function(cell) {
			return E('td', { 'class': 'td' }, String(cell));
		}));
	})));
}

function state(value) {
	if (value == null) return _('Unavailable');
	return value ? _('Enabled') : _('Disabled');
}

function count(value) {
	return value == null ? _('Unavailable') : value.toLocaleString(document.documentElement.lang || undefined);
}

function report(error) {
	ui.addNotification(null, E('p', {}, error.message || String(error)), 'error');
}

return view.extend({
	load: function() { return status(); },

	render: function(initial) {
		var info = E('div'), snapshot = E('div'), admission = E('div');
		var refresh = E('button', {
			'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, function() {
				return status().then(showStatus).catch(report);
			})
		}, _('Refresh engine status'));

		function showStatus(s) {
			var w = s.woe || {};
			info.replaceChildren(table([ _('Engine status'), _('Current value') ], [
				[ _('Hardware flow offloading in firewall settings'), state(s.firewall) ],
				[ _('PPE admission of new connections'), state(s.admission) ],
				[ _('WOE wireless chip attachment'), state(w.attached) ],
				[ _('Station binding / receive queue / Block Ack reordering'),
				  [w.sta_bound, w.rx_active, w.ba_active].map(state).join(' / ') ],
				[ _('Receive write-pointer polling interval (ticks)'), count(w.rx_poll_ticks) ],
				[ _('Completed wireless transmissions (tokens)'), count(w.tx_free) ],
				[ _('Reclaimed buffers'), count(w.rls_bufs) ],
				[ _('Reclaim misses / allocation failures / unknown DMA addresses'),
				  [w.rls_misses, w.origin_oom, w.unknown_dma].map(count).join(' / ') ]
			]), E('p', {}, _('Status read at %s').format(new Date().toLocaleTimeString(document.documentElement.lang || undefined))));
			admission.replaceChildren();
			if (L.hasViewPermission() && s.admission != null) {
				var button = E('button', { 'class': 'btn cbi-button-action',
					'click': ui.createHandlerFn(null, function() {
						return setAdmission(!s.admission).then(function(result) {
							if (result.error) throw new Error(_(result.error));
							return status().then(showStatus);
						}).catch(report);
					})
				}, s.admission ? _('Pause offloading new connections') : _('Resume offloading new connections'));
				button.disabled = !s.admission && !s.firewall;
				admission.appendChild(button);
			}
		}

		var readFlows = E('button', {
			'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, function() {
				return flows().then(function(result) {
					if (result.error) throw new Error(_(result.error));
					var rows = [ [ 'up', _('LAN → Wi-Fi') ], [ 'down', _('Wi-Fi → LAN') ] ].map(function(item) {
						var dir = result.totals[item[0]];
						return [ item[1], count(dir.entries), count(dir.packets), count(dir.bytes) ];
					});
					snapshot.replaceChildren(table([ _('Direction'), _('Flow entries'), _('Matched packets'), _('Matched bytes') ], rows),
						E('p', {}, _('Snapshot taken at %s').format(new Date().toLocaleTimeString(document.documentElement.lang || undefined)) +
						    (result.uncounted ? ' · ' + _('Entries without counters: %s').format(count(result.uncounted)) : '')));
				}).catch(report);
			})
		}, _('Read flow table snapshot'));

		showStatus(initial);
		return E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('Hardware acceleration')), info, refresh,
			E('h3', {}, _('PPE hardware flow table')),
			E('p', {}, _('The snapshot counts flows currently in the table by direction. Totals may decrease as flows expire.')),
			readFlows, snapshot,
			E('h3', {}, _('Offloading new connections')),
			E('p', {}, _('Existing hardware flows continue forwarding until they expire. When the uplink reconnects, the firewall settings take effect again.')),
			admission, E('p', {}, E('a', { href: L.url('admin/network/firewall') }, _('Open firewall settings')))
		]);
	},
	handleSaveApply: null, handleSave: null, handleReset: null
});
