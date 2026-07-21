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

function statusLabel(text, style, title) {
	return E('span', {
		'class': 'label ' + style,
		'style': 'display:inline-block;min-width:6em;text-align:center',
		'title': title || ''
	}, [ text ]);
}

function probeAge(data) {
	if (!data.last_probe_at)
		return null;
	return Math.max(0, Math.floor(Date.now() / 1000) - Number(data.last_probe_at));
}

function probeIsStale(data) {
	var age = probeAge(data);
	return !!data.probe_stale || (age != null && age > Number(data.probe_stale_after_seconds || 0));
}

function summaryCard(title, value, detail) {
	return E('div', {
		'style': 'flex:1 1 12em;min-width:12em;border:1px solid var(--border-color-medium, #ccc);border-radius:.35em;padding:.9em 1em'
	}, [
		E('div', { 'class': 'cbi-section-descr' }, [ title ]),
		E('div', { 'style': 'font-size:1.55em;font-weight:600;line-height:1.5;min-height:1.5em' }, [ value ]),
		E('div', { 'class': 'cbi-section-descr' }, [ detail ])
	]);
}

function timelineView(data) {
	var bucketSeconds = 900;
	var end = Math.floor(Number(data.generated_at || Date.now() / 1000) / bucketSeconds) * bucketSeconds;
	var available = {};
	var scopeSeen = { wwan: false, ethwan: false };
	(data.timeline || []).forEach(function(bucket) {
		available[bucket.started_at] = bucket;
	});
	var colors = {
		online: '#2da44e',
		degraded: '#bf8700',
		offline: '#cf222e',
		unobserved: '#9a9ea3'
	};
	var cells = [];
	for (var index = 95; index >= 0; index--) {
		var started = end - index * bucketSeconds;
		var bucket = available[started];
		var observed = bucket ? Math.min(bucketSeconds, Number(bucket.observed_seconds) || 0) : 0;
		var state = 'unobserved';
		if (observed > 0) {
			if (Number(bucket.internet_seconds) < observed) {
				state = 'offline';
			}
			else {
				var degraded = [ 'wwan', 'ethwan' ].some(function(scope) {
					var values = bucket[scope] || {};
					return Number(values.outages) > 0 ||
						(scopeSeen[scope] && Number(values.internet_seconds) < observed);
				});
				state = degraded ? 'degraded' : 'online';
			}
		}
		var stateText = {
			online: _('Verified online'),
			degraded: _('Uplink degraded; internet preserved'),
			offline: _('Router-wide internet outage'),
			unobserved: _('Not observed')
		}[state];
		var coverage = Math.round(observed * 100 / bucketSeconds);
		var background = observed > 0 && observed < bucketSeconds
			? 'linear-gradient(to right,%s 0%%,%s %d%%,%s %d%%,%s 100%%)'.format(colors[state], colors[state], coverage, colors.unobserved, coverage, colors.unobserved)
			: colors[state];
		cells.push(E('span', {
			'aria-hidden': 'true',
			'style': 'display:block;height:1.35em;background:%s'.format(background),
			'title': _('%s to %s: %s; observed %s').format(formatDate(started), formatDate(started + bucketSeconds), stateText, formatDuration(observed))
		}));
		[ 'wwan', 'ethwan' ].forEach(function(scope) {
			var values = bucket && bucket[scope] || {};
			if (Number(values.link_seconds) > 0 || Number(values.outages) > 0)
				scopeSeen[scope] = true;
		});
	}
	var legend = [
		[ 'online', _('Online') ],
		[ 'degraded', _('Uplink degraded') ],
		[ 'offline', _('Router-wide outage') ],
		[ 'unobserved', _('Not observed') ]
	].map(function(item) {
		return E('span', { 'style': 'white-space:nowrap' }, [
			E('span', { 'style': 'display:inline-block;width:.8em;height:.8em;margin-right:.3em;background:%s'.format(colors[item[0]]) }),
			item[1]
		]);
	});
	return E('div', {}, [
		E('div', {
			'role': 'img',
			'aria-label': _('Internet health timeline for the last 24 hours'),
			'style': 'display:grid;grid-template-columns:repeat(96,minmax(2px,1fr));gap:1px'
		}, cells),
		E('div', { 'style': 'display:flex;justify-content:space-between;margin-top:.25em' }, [
			E('span', { 'class': 'cbi-section-descr' }, [ _('24 hours ago') ]),
			E('span', { 'class': 'cbi-section-descr' }, [ _('Now') ])
		]),
		E('div', { 'class': 'cbi-section-descr', 'style': 'display:flex;flex-wrap:wrap;gap:.4em 1em;margin-top:.35em' }, legend)
	]);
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
		var overall = data.scopes.overall || {};
		var routing = data.routing || {};
		var stale = probeIsStale(data);
		var age = probeAge(data);
		var internetNow;
		var internetDetail;
		if (!data.last_probe_at) {
			internetNow = statusLabel(_('Waiting'), 'notice');
			internetDetail = _('No DNS and web probe has completed yet');
		}
		else if (stale) {
			internetNow = statusLabel(_('Stale'), 'notice');
			internetDetail = _('Last result was %s ago').format(formatDuration(age));
		}
		else {
			internetNow = stateLabel(overall.internet_up, _('Online'), _('Offline'), reasonLabel(overall.failure_reason));
			internetDetail = reasonLabel(overall.failure_reason);
		}
		var currentInternet = stale || !overall.internet_up ? '—' : formatDuration(overall.current_internet_seconds);
		var currentInternetDetail = stale
			? _('Waiting for a fresh probe')
			: (overall.internet_up
				? _('Verified without interruption')
				: (overall.current_outage_seconds
					? _('Offline for %s').format(formatDuration(overall.current_outage_seconds))
					: reasonLabel(overall.failure_reason)));
		var outageDetail = overall.current_outage_seconds
			? _('Ongoing router-wide outage: %s').format(formatDuration(overall.current_outage_seconds))
			: (overall.last_outage_seconds
				? _('Last router-wide outage: %s').format(formatDuration(overall.last_outage_seconds))
				: _('Uplink-only failures are excluded'));
		var activePath = labels[routing.active_uplink];
		if (!activePath && routing.active_uplink == 'other')
			activePath = _('Other route (%s)').format(routing.active_device || _('unknown device'));
		if (!activePath)
			activePath = _('No default route');
		var routeDetail;
		if (stale) {
			routeDetail = _('Probe results are stale');
		}
		else if (routing.redundancy_verified) {
			routeDetail = _('Verified backup: %s').format(labels[routing.backup_uplink] || routing.backup_uplink);
		}
		else if (routing.active_internet_up) {
			routeDetail = _('No second verified uplink');
		}
		else if (Number(routing.online_uplinks) > 0) {
			routeDetail = _('Default route is unverified; another uplink passes probes');
		}
		else {
			routeDetail = _('No uplink currently passes verification');
		}
		var availabilityValue = data.coverage_sufficient
			? formatPercentage(overall.internet_24h_percent)
			: _('Collecting data');
		var coverageDetail = _('%s of 24 hours observed (%s coverage); %s since reset').format(
			formatDuration(data.coverage_24h_seconds),
			formatPercentage(data.coverage_24h_percent),
			formatPercentage(overall.internet_percent));
		var cards = E('div', {
			'style': 'display:flex;flex-wrap:wrap;gap:.75em;margin:.75em 0 1em'
		}, [
			summaryCard(_('Internet now'), internetNow, internetDetail),
			summaryCard(_('Active internet path'), activePath, routeDetail),
			summaryCard(_('Availability · last 24 hours'), availabilityValue, coverageDetail),
			summaryCard(_('Router-wide outages · last 24 hours'), String(overall.outages_24h || 0), outageDetail),
			summaryCard(_('Uninterrupted internet'), currentInternet, currentInternetDetail)
		]);
		var rows = [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th left' }, [ _('Uplink') ]),
				E('th', { 'class': 'th left' }, [ _('Status') ]),
				E('th', { 'class': 'th left' }, [ _('Current') ]),
				E('th', { 'class': 'th right' }, [ _('Availability while linked') ]),
				E('th', { 'class': 'th right' }, [ _('Since reset') ]),
				E('th', { 'class': 'th right' }, [ _('History since reset') ])
			])
		];

		[ 'wwan', 'ethwan' ].forEach(function(scope) {
			var stats = data.scopes[scope] || {};
			var transition = stats.link_up ? stats.last_reconnect_at : stats.last_disconnect_at;
			var transitionTitle = transition
				? (stats.link_up ? _('Last reconnected: %s') : _('Last disconnected: %s')).format(formatDate(transition))
				: _('No recorded link transition');
			var current = stale
				? _('Probe result is stale')
				: (stats.internet_up
					? _('Online for %s').format(formatDuration(stats.current_internet_seconds))
					: (stats.current_outage_seconds
						? _('Offline for %s').format(formatDuration(stats.current_outage_seconds))
						: reasonLabel(stats.failure_reason)));
			var windowDetail = stats.observed_24h_seconds
				? _('%s linked; %d outages').format(formatDuration(stats.observed_24h_seconds), stats.outages_24h || 0)
				: _('No link time in this window');
			var lastOutage = stats.last_outage_seconds
				? _('Last outage: %s').format(formatDuration(stats.last_outage_seconds))
				: _('No completed outage recorded');
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left' }, [ labels[scope] ]),
				E('td', { 'class': 'td left' }, [
					stateLabel(stats.link_up, _('Connected'), _('Disconnected'), transitionTitle),
					' ',
					stale
						? statusLabel(_('Stale'), 'notice')
						: stateLabel(stats.internet_up, _('Online'), _('Offline'), reasonLabel(stats.failure_reason)),
					E('div', { 'class': 'cbi-section-descr', 'style': 'margin-top:.25em' }, [ stale ? _('Internet result needs refresh') : reasonLabel(stats.failure_reason) ])
				]),
				E('td', { 'class': 'td left' }, [
					current,
					E('div', { 'class': 'cbi-section-descr' }, [ stats.link_up
						? _('Link connected for %s').format(formatDuration(stats.current_link_seconds))
						: _('Link is disconnected') ])
				]),
				E('td', { 'class': 'td right' }, [
					formatPercentage(stats.internet_24h_percent),
					E('div', { 'class': 'cbi-section-descr' }, [ windowDetail ])
				]),
				E('td', { 'class': 'td right' }, [
					formatPercentage(stats.internet_percent),
					E('div', { 'class': 'cbi-section-descr' }, [ _('%s total link time').format(formatDuration(stats.link_up_seconds)) ])
				]),
				E('td', { 'class': 'td right' }, [
					_('%d disconnects / %d reconnects').format(stats.disconnects || 0, stats.reconnects || 0),
					E('div', { 'class': 'cbi-section-descr' }, [ lastOutage ])
				])
			]));
		});

		var outageRows = [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th left' }, [ _('Started') ]),
				E('th', { 'class': 'th left' }, [ _('Affected upstream') ]),
				E('th', { 'class': 'th left' }, [ _('Impact') ]),
				E('th', { 'class': 'th left' }, [ _('Cause') ]),
				E('th', { 'class': 'th right' }, [ _('Duration') ]),
				E('th', { 'class': 'th left' }, [ _('Recovered') ])
			])
		];
		(data.outages || []).forEach(function(outage) {
			outageRows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left' }, [ formatDate(outage.started_at) ]),
				E('td', { 'class': 'td left' }, [ labels[outage.scope] || outage.scope ]),
				E('td', { 'class': 'td left' }, [ outage.service_impact
					? statusLabel(_('Router-wide'), 'warning', _('Clients lost verified internet access'))
					: statusLabel(_('Uplink only'), 'notice', _('Another uplink may have preserved internet access')) ]),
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
			cards,
			E('h4', {}, [ _('Internet health · last 24 hours') ]),
			timelineView(data),
			stale
				? E('div', { 'class': 'alert-message warning' }, [
					_('Connectivity status is stale. The last completed DNS and web probe was %s ago.').format(formatDuration(age))
				])
				: E('p', { 'class': 'cbi-section-descr' }, [
					data.last_probe_at
						? _('Last DNS and web probe: %s.').format(formatDate(data.last_probe_at))
						: _('Waiting for the first DNS and web probe.')
				]),
			E('h4', {}, [ _('Uplink details') ]),
			E('table', { 'class': 'table' }, rows),
			E('p', { 'class': 'cbi-section-descr' }, [
				_('Per-uplink availability is verified-internet time divided by that uplink’s link-up time. Overall availability uses router-on time.')
			]),
			E('h4', {}, [ _('Recent verified-internet outages') ]),
			(data.outages || []).length
				? E('table', { 'class': 'table' }, outageRows)
				: E('p', { 'class': 'cbi-section-descr' }, [ _('No completed outages have been recorded since the last reset.') ])
		]);
	}
});
