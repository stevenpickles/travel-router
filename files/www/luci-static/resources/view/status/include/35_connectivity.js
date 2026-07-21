'use strict';
'require baseclass';
'require fs';
'require ui';

function formatDuration(seconds) {
	return '%t'.format(Number(seconds) || 0);
}

function formatDate(epoch) {
	return epoch ? new Date(epoch * 1000).toLocaleString() : _('Waiting for synchronized time');
}

function stateLabel(active, good, bad) {
	return E('span', {
		'class': active ? 'label success' : 'label warning',
		'style': 'display:inline-block;min-width:6em;text-align:center'
	}, [ active ? good : bad ]);
}

return baseclass.extend({
	title: _('Upstream Connectivity'),

	load: function() {
		return fs.exec('/usr/sbin/travel-router-connectivity', [ 'status' ]).then(function(result) {
			return JSON.parse(result.stdout || '{}');
		}).catch(function() {
			return { running: false };
		});
	},

	handleReset: function() {
		ui.showModal(_('Reset connectivity statistics?'), [
			E('p', {}, _('This permanently clears accumulated uptime, event counts, and internet availability history.')),
			E('div', { 'class': 'right' }, [
				E('button', {
					'class': 'btn',
					'click': ui.hideModal
				}, [ _('Cancel') ]),
				' ',
				E('button', {
					'class': 'btn cbi-button-negative important',
					'click': function() {
						return fs.exec('/usr/sbin/travel-router-connectivity', [ 'reset' ]).then(function() {
							ui.hideModal();
						}).catch(function(error) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, [
								_('Unable to reset connectivity statistics: %s').format(error.message)
							]));
						});
					}
				}, [ _('Reset statistics') ])
			])
		]);
	},

	render: function(data) {
		if (!data.running || !data.scopes)
			return E('div', { 'class': 'alert-message warning' }, [
				_('The connectivity monitor is not running.')
			]);

		var labels = {
			overall: _('Overall'),
			wwan: _('Wi-Fi (wwan)'),
			ethwan: _('Ethernet (ethwan)')
		};
		var rows = [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th left' }, [ _('Upstream') ]),
				E('th', { 'class': 'th center' }, [ _('Link') ]),
				E('th', { 'class': 'th center' }, [ _('Internet') ]),
				E('th', { 'class': 'th right' }, [ _('Total uptime') ]),
				E('th', { 'class': 'th right' }, [ _('Disconnects') ]),
				E('th', { 'class': 'th right' }, [ _('Reconnects') ]),
				E('th', { 'class': 'th right' }, [ _('Internet availability') ])
			])
		];

		[ 'overall', 'wwan', 'ethwan' ].forEach(function(scope) {
			var stats = data.scopes[scope] || {};
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left' }, [ labels[scope] ]),
				E('td', { 'class': 'td center' }, [
					stateLabel(stats.link_up, _('Connected'), _('Disconnected'))
				]),
				E('td', { 'class': 'td center' }, [
					stateLabel(stats.internet_up, _('Online'), _('Offline'))
				]),
				E('td', { 'class': 'td right' }, [ formatDuration(stats.link_up_seconds) ]),
				E('td', { 'class': 'td right' }, [ String(stats.disconnects || 0) ]),
				E('td', { 'class': 'td right' }, [ String(stats.reconnects || 0) ]),
				E('td', { 'class': 'td right' }, [
					Number(stats.internet_percent || 0).toFixed(2) + '%'
				])
			]));
		});

		return E('div', {}, [
			E('div', {
				'style': 'display:flex;justify-content:space-between;gap:1em;align-items:center;flex-wrap:wrap;margin-bottom:.75em'
			}, [
				E('span', {}, [
					_('Measured since %s; powered-off time is excluded.').format(formatDate(data.period_started_at))
				]),
				E('button', {
					'class': 'btn cbi-button-reset',
					'click': ui.createHandlerFn(this, 'handleReset')
				}, [ _('Reset statistics') ])
			]),
			E('table', { 'class': 'table' }, rows),
			E('p', { 'class': 'cbi-section-descr' }, [
				data.last_probe_at
					? _('Last DNS and web probe: %s.').format(formatDate(data.last_probe_at))
					: _('Waiting for the first DNS and web probe.')
			])
		]);
	}
});
