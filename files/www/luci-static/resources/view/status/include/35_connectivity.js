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

function formatPercentage(value) {
	return value == null ? _('N/A') : Number(value).toFixed(2) + '%';
}

function reasonLabel(reason) {
	var reasons = {
		none: _('Verified online'),
		not_checked: _('Waiting for first probe'),
		link_down: _('Link disconnected'),
		interface_unavailable: _('Interface unavailable'),
		no_device: _('No layer-3 device'),
		no_dns_servers: _('No DNS servers'),
		dns_failed: _('DNS lookup failed'),
		web_timeout: _('Web probe timed out'),
		web_failed: _('Web probe failed'),
		captive_portal: _('Captive portal detected'),
		unexpected_http_status: _('Unexpected web response'),
		all_upstreams_failed: _('All upstream probes failed'),
		unknown: _('Unknown probe failure')
	};
	return reasons[reason] || reasons.unknown;
}

function stateLabel(active, good, bad, title) {
	return E('span', {
		'class': active ? 'label success' : 'label warning',
		'style': 'display:inline-block;min-width:6em;text-align:center',
		'title': title || ''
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
				E('th', { 'class': 'th right' }, [ _('Current connection') ]),
				E('th', { 'class': 'th right' }, [ _('Total connected') ]),
				E('th', { 'class': 'th right' }, [ _('Disconnects / reconnects') ]),
				E('th', { 'class': 'th right' }, [ _('Last outage') ]),
				E('th', { 'class': 'th right' }, [ _('Internet availability') ])
			])
		];

		[ 'overall', 'wwan', 'ethwan' ].forEach(function(scope) {
			var stats = data.scopes[scope] || {};
			var transition = stats.link_up ? stats.last_reconnect_at : stats.last_disconnect_at;
			var transitionTitle = transition
				? (stats.link_up ? _('Last reconnected: %s') : _('Last disconnected: %s')).format(formatDate(transition))
				: _('No recorded link transition');
			var basisTitle = stats.percentage_basis == 'router_time'
				? _('Verified internet time divided by all router-on time since reset')
				: _('Verified internet time divided by this upstream’s link-up time');
			var outage = stats.current_outage_seconds
				? _('Ongoing: %s').format(formatDuration(stats.current_outage_seconds))
				: (stats.last_outage_seconds ? formatDuration(stats.last_outage_seconds) : '—');
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left' }, [ labels[scope] ]),
				E('td', { 'class': 'td center' }, [
					stateLabel(stats.link_up, _('Connected'), _('Disconnected'), transitionTitle)
				]),
				E('td', { 'class': 'td center' }, [
					stateLabel(stats.internet_up, _('Online'), _('Offline'), reasonLabel(stats.failure_reason)),
					E('div', { 'class': 'cbi-section-descr', 'style': 'margin-top:.25em' }, [ reasonLabel(stats.failure_reason) ])
				]),
				E('td', { 'class': 'td right' }, [ stats.link_up ? formatDuration(stats.current_link_seconds) : '—' ]),
				E('td', { 'class': 'td right' }, [ formatDuration(stats.link_up_seconds) ]),
				E('td', { 'class': 'td right' }, [ '%d / %d'.format(stats.disconnects || 0, stats.reconnects || 0) ]),
				E('td', { 'class': 'td right' }, [ outage ]),
				E('td', { 'class': 'td right' }, [
					E('span', { 'title': basisTitle }, [ formatPercentage(stats.internet_percent) ])
				])
			]));
		});

		var outageRows = [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th left' }, [ _('Started') ]),
				E('th', { 'class': 'th left' }, [ _('Affected upstream') ]),
				E('th', { 'class': 'th left' }, [ _('Cause') ]),
				E('th', { 'class': 'th right' }, [ _('Duration') ]),
				E('th', { 'class': 'th left' }, [ _('Recovered') ])
			])
		];
		(data.outages || []).forEach(function(outage) {
			outageRows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left' }, [ formatDate(outage.started_at) ]),
				E('td', { 'class': 'td left' }, [ labels[outage.scope] || outage.scope ]),
				E('td', { 'class': 'td left' }, [ reasonLabel(outage.reason) ]),
				E('td', { 'class': 'td right' }, [ formatDuration(outage.duration_seconds) ]),
				E('td', { 'class': 'td left' }, [ formatDate(outage.ended_at) ])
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
			]),
			E('h4', {}, [ _('Recent verified-internet outages') ]),
			(data.outages || []).length
				? E('table', { 'class': 'table' }, outageRows)
				: E('p', { 'class': 'cbi-section-descr' }, [ _('No completed outages have been recorded since the last reset.') ])
		]);
	}
});
