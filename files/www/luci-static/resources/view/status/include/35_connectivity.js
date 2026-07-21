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
		no_dns_servers_ip_reachable: _('No DNS servers; fixed IPs respond'),
		dns_failed: _('DNS lookup failed'),
		dns_failed_ip_reachable: _('DNS failed; fixed IPs respond'),
		web_timeout: _('Web probe timed out'),
		web_failed: _('Web probe failed'),
		web_failed_ip_reachable: _('Hostname checks failed; fixed IPs respond'),
		captive_portal: _('Captive portal detected'),
		unexpected_http_status: _('Unexpected web response'),
		all_upstreams_failed: _('All upstream probes failed'),
		unknown: _('Unknown probe failure')
	};
	return reasons[reason] || reasons.unknown;
}

function reasonAdvice(reason) {
	var advice = {
		link_down: _('Check the uplink cable, Wi-Fi association, or interface state.'),
		interface_unavailable: _('Check that the configured network interface exists and is enabled.'),
		no_device: _('Check whether netifd assigned a layer-3 device to the uplink.'),
		no_dns_servers: _('Check whether the upstream supplied usable DNS servers.'),
		no_dns_servers_ip_reachable: _('IP connectivity works; configure usable DNS servers for this uplink.'),
		dns_failed: _('Check upstream DNS reachability or try another DNS resolver.'),
		dns_failed_ip_reachable: _('IP connectivity works; check upstream DNS reachability or try another resolver.'),
		web_timeout: _('Check upstream signal, congestion, and gateway reachability.'),
		web_failed: _('Check the upstream route and configured connectivity probe.'),
		web_failed_ip_reachable: _('IP connectivity works; check DNS, HTTP interception, or blocked probe hostnames.'),
		captive_portal: _('Open the upstream login page and complete captive-portal authentication.'),
		unexpected_http_status: _('Check whether the probe is intercepted or its expected response changed.'),
		all_upstreams_failed: _('Check both uplinks; neither currently passes DNS and web verification.'),
		unknown: _('Inspect the uplink state and run a fresh connectivity check.')
	};
	return advice[reason] || advice.unknown;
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

function probeEvidenceText(stats, policy) {
	var evidence = stats.probe_evidence || {};
	policy = policy || {};
	return _('Hostname checks: %d/%d (need %d); fixed IPs: %d/%d (need %d)').format(
		Number(evidence.web_successes) || 0,
		Number(evidence.web_total) || Number(policy.web_total) || 0,
		Number(policy.web_success_threshold) || 0,
		Number(evidence.ip_successes) || 0,
		Number(evidence.ip_total) || Number(policy.ip_total) || 0,
		Number(policy.ip_success_threshold) || 0);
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
	var detailRows = [
		E('tr', { 'class': 'tr table-titles' }, [
			E('th', { 'class': 'th left' }, [ _('Interval') ]),
			E('th', { 'class': 'th right' }, [ _('Observed') ]),
			E('th', { 'class': 'th right' }, [ _('Verified') ]),
			E('th', { 'class': 'th right' }, [ _('Outage') ]),
			E('th', { 'class': 'th left' }, [ _('Interpretation') ])
		])
	];
	for (var index = 95; index >= 0; index--) {
		var started = end - index * bucketSeconds;
		var bucket = available[started];
		var observed = bucket ? Math.min(bucketSeconds, Math.max(0, Number(bucket.observed_seconds) || 0)) : 0;
		var online = bucket ? Math.min(observed, Math.max(0, Number(bucket.internet_seconds) || 0)) : 0;
		var offline = observed - online;
		var state = 'unobserved';
		var degraded = false;
		if (observed > 0) {
			degraded = [ 'wwan', 'ethwan' ].some(function(scope) {
				var values = bucket[scope] || {};
				return Number(values.outages) > 0 ||
					(scopeSeen[scope] && Number(values.internet_seconds) < observed);
			});
			state = offline > 0 ? 'offline' : (degraded ? 'degraded' : 'online');
		}
		var stateText = {
			online: _('Verified online'),
			degraded: _('Uplink degraded; internet preserved'),
			offline: online > 0 ? _('Intermittent router-wide outage') : _('Router-wide internet outage'),
			unobserved: _('Not observed')
		}[state];
		var verifiedPercent = Math.round(online * 100 / bucketSeconds);
		var observedPercent = Math.round(observed * 100 / bucketSeconds);
		var verifiedColor = degraded && offline == 0 ? colors.degraded : colors.online;
		var background = observed > 0
			? 'linear-gradient(to right,%s 0%%,%s %d%%,%s %d%%,%s %d%%,%s %d%%,%s 100%%)'.format(
				verifiedColor, verifiedColor, verifiedPercent,
				colors.offline, verifiedPercent, colors.offline, observedPercent,
				colors.unobserved, observedPercent, colors.unobserved)
			: colors.unobserved;
		var detail = _('%s verified; %s router-wide outage; %s observed').format(
			formatDuration(online),
			formatDuration(offline),
			formatDuration(observed));
		cells.push(E('span', {
			'aria-hidden': 'true',
			'style': 'display:block;height:1.35em;background:%s'.format(background),
			'title': _('%s to %s: %s; %s').format(formatDate(started), formatDate(started + bucketSeconds), stateText, detail)
		}));
		detailRows.push(E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, [ _('%s to %s').format(formatDate(started), formatDate(started + bucketSeconds)) ]),
			E('td', { 'class': 'td right' }, [ formatDuration(observed) ]),
			E('td', { 'class': 'td right' }, [ formatDuration(online) ]),
			E('td', { 'class': 'td right' }, [ formatDuration(offline) ]),
			E('td', { 'class': 'td left' }, [ stateText ])
		]));
		[ 'wwan', 'ethwan' ].forEach(function(scope) {
			var values = bucket && bucket[scope] || {};
			if (Number(values.link_seconds) > 0 || Number(values.outages) > 0)
				scopeSeen[scope] = true;
		});
	}
	var legend = [
		[ 'online', _('Online') ],
		[ 'degraded', _('Uplink degraded') ],
		[ 'offline', _('Router-wide outage time') ],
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
		E('div', { 'class': 'cbi-section-descr', 'style': 'display:flex;flex-wrap:wrap;gap:.4em 1em;margin-top:.35em' }, legend),
		E('details', { 'style': 'margin-top:.65em' }, [
			E('summary', { 'style': 'cursor:pointer' }, [ _('View accessible timeline details') ]),
			E('div', { 'style': 'overflow-x:auto;margin-top:.5em' }, [ E('table', { 'class': 'table' }, detailRows) ])
		])
	]);
}

function detailMetric(label, value, detail) {
	return E('div', { 'style': 'flex:1 1 9em;min-width:9em' }, [
		E('div', { 'class': 'cbi-section-descr' }, [ label ]),
		E('div', { 'style': 'font-weight:600;margin:.1em 0' }, [ value ]),
		E('div', { 'class': 'cbi-section-descr' }, [ detail ])
	]);
}

function routeLabel(route, labels) {
	if (labels[route])
		return labels[route];
	if (route == 'other')
		return _('Other route');
	return _('No default route');
}

function activeIncidentView(data, stale, labels) {
	if (stale || !data.last_probe_at)
		return null;

	var overall = data.scopes.overall || {};
	var routing = data.routing || {};
	var routeMismatch = !routing.active_internet_up && Number(routing.online_uplinks) > 0;
	var affected = [ 'wwan', 'ethwan' ].filter(function(scope) {
		var stats = data.scopes[scope] || {};
		return !stats.internet_up && Number(stats.current_outage_seconds) > 0;
	});
	var routerWide = !overall.internet_up && Number(overall.current_outage_seconds) > 0;
	if (!routerWide && !routeMismatch && (!overall.internet_up || !affected.length))
		return null;

	var activeStats = data.scopes[routing.active_uplink] || {};
	var reason = routerWide
		? overall.failure_reason
		: (routeMismatch ? activeStats.failure_reason : (data.scopes[affected[0]] || {}).failure_reason);
	var duration = routerWide
		? Number(overall.current_outage_seconds)
		: affected.reduce(function(longest, scope) {
			return Math.max(longest, Number((data.scopes[scope] || {}).current_outage_seconds) || 0);
		}, 0);
	var title = routeMismatch
		? _('Active internet path needs attention')
		: (routerWide
		? _('Internet outage in progress · %s').format(formatDuration(duration))
		: _('Uplink disruption in progress · %s').format(formatDuration(duration)));
	var impact = routeMismatch
		? _('%s is the preferred route but does not pass verification. Another uplink passes independent probes, but client failover is not guaranteed.').format(routeLabel(routing.active_uplink, labels))
		: (routerWide
		? _('Clients do not have verified internet access.')
		: _('%s affected; another uplink passes independent verification.').format(affected.map(function(scope) {
			return labels[scope] || scope;
		}).join(', ')));

	return E('div', {
		'class': 'alert-message ' + (routerWide ? 'error' : 'warning'),
		'style': 'margin:.75em 0'
	}, [
		E('strong', {}, [ title ]),
		E('div', { 'style': 'margin-top:.35em' }, [
			_('%s %s Cause: %s').format(impact, reasonAdvice(reason), reasonLabel(reason))
		])
	]);
}

function groupIncidents(outages) {
	var incidents = [];
	(outages || []).slice().sort(function(a, b) {
		return Number(a.started_at) - Number(b.started_at);
	}).forEach(function(outage) {
		var started = Number(outage.started_at) || 0;
		var ended = Number(outage.ended_at) || started;
		var incident = incidents.length ? incidents[incidents.length - 1] : null;
		if (!incident || started > incident.ended_at) {
			incident = {
				started_at: started,
				ended_at: ended,
				records: [],
				service_impact: false,
				service_seconds: 0,
				uplink_seconds: 0
			};
			incidents.push(incident);
		}
		incident.started_at = Math.min(incident.started_at, started);
		incident.ended_at = Math.max(incident.ended_at, ended);
		incident.records.push(outage);
		incident.service_impact = incident.service_impact || !!outage.service_impact;
		if (outage.service_impact)
			incident.service_seconds = Math.max(incident.service_seconds, Number(outage.duration_seconds) || 0);
		else
			incident.uplink_seconds = Math.max(incident.uplink_seconds, Number(outage.duration_seconds) || 0);
	});
	return incidents.reverse();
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
		var probePolicy = data.probe_policy || {};
		var overallEvidence = overall.probe_evidence || {};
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
		else if (!overall.internet_up && overallEvidence.ip_reachable) {
			internetNow = statusLabel(_('Degraded'), 'notice', reasonLabel(overall.failure_reason));
			internetDetail = _('%s · %s').format(reasonLabel(overall.failure_reason), probeEvidenceText(overall, probePolicy));
		}
		else {
			internetNow = stateLabel(overall.internet_up, _('Online'), _('Offline'), reasonLabel(overall.failure_reason));
			internetDetail = _('%s · %s').format(reasonLabel(overall.failure_reason), probeEvidenceText(overall, probePolicy));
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
		if (Number(routing.changes_since_reset) > 0) {
			routeDetail = _('%s · %d route changes since reset; last %s').format(
				routeDetail,
				Number(routing.changes_since_reset),
				formatDate(routing.last_changed_at));
		}
		else {
			routeDetail = _('%s · No route changes since reset').format(routeDetail);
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
		var uplinkCards = [];

		[ 'wwan', 'ethwan' ].forEach(function(scope) {
			var stats = data.scopes[scope] || {};
			var evidence = stats.probe_evidence || {};
			var transition = stats.link_up ? stats.last_reconnect_at : stats.last_disconnect_at;
			var transitionTitle = transition
				? (stats.link_up ? _('Last reconnected: %s') : _('Last disconnected: %s')).format(formatDate(transition))
				: _('No recorded link transition');
			var currentInternet = stale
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
			var currentLink = stats.link_up
				? formatDuration(stats.current_link_seconds)
				: _('Disconnected');
			var totalConnectionDetail = _('%s verified-internet availability since reset').format(
				formatPercentage(stats.internet_percent));
			var eventDetail = transition
				? _('Last transition: %s; %s').format(formatDate(transition), lastOutage)
				: lastOutage;
			uplinkCards.push(E('div', {
				'style': 'border:1px solid var(--border-color-medium, #ccc);border-radius:.35em;padding:.9em 1em;min-width:0'
			}, [
				E('div', { 'style': 'display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:.5em;margin-bottom:.8em' }, [
					E('strong', { 'style': 'font-size:1.15em' }, [ labels[scope] ]),
					E('span', {}, [
						stateLabel(stats.link_up, _('Connected'), _('Disconnected'), transitionTitle),
						' ',
						stale
							? statusLabel(_('Stale'), 'notice')
							: (!stats.internet_up && evidence.ip_reachable
								? statusLabel(_('Degraded'), 'notice', reasonLabel(stats.failure_reason))
								: stateLabel(stats.internet_up, _('Online'), _('Offline'), reasonLabel(stats.failure_reason)))
					])
				]),
				E('div', { 'class': 'cbi-section-descr', 'style': 'margin:-.45em 0 .8em' }, [ stale
					? _('Internet result needs refresh')
					: _('%s · %s').format(reasonLabel(stats.failure_reason), probeEvidenceText(stats, probePolicy)) ]),
				E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:1em' }, [
					detailMetric(_('Current connection'), currentLink, currentInternet),
					detailMetric(_('Total connected · since reset'), formatDuration(stats.link_up_seconds), totalConnectionDetail),
					detailMetric(_('Internet availability · last 24 hours'), formatPercentage(stats.internet_24h_percent), windowDetail),
					detailMetric(_('Disconnects / reconnects · since reset'), _('%d / %d').format(stats.disconnects || 0, stats.reconnects || 0), eventDetail)
				])
			]));
		});

		var incidentRows = [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th left' }, [ _('Started') ]),
				E('th', { 'class': 'th left' }, [ _('Impact') ]),
				E('th', { 'class': 'th left' }, [ _('What happened') ]),
				E('th', { 'class': 'th right' }, [ _('Duration') ]),
				E('th', { 'class': 'th left' }, [ _('Recovered') ])
			])
		];
		var incidents = groupIncidents(data.outages);
		var activity = incidents.map(function(incident) {
			return { type: 'incident', occurred_at: incident.started_at, incident: incident };
		}).concat((data.route_changes || []).map(function(change) {
			return { type: 'route', occurred_at: Number(change.changed_at) || 0, change: change };
		})).sort(function(a, b) {
			return b.occurred_at - a.occurred_at;
		});
		activity.forEach(function(entry) {
			if (entry.type == 'route') {
				incidentRows.push(E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td left' }, [ formatDate(entry.change.changed_at) ]),
					E('td', { 'class': 'td left' }, [ statusLabel(_('Route change'), 'notice') ]),
					E('td', { 'class': 'td left' }, [
						_('%s → %s').format(routeLabel(entry.change.from, labels), routeLabel(entry.change.to, labels)),
						E('div', { 'class': 'cbi-section-descr' }, [ _('Preferred IPv4 default route changed') ])
					]),
					E('td', { 'class': 'td right' }, [ '—' ]),
					E('td', { 'class': 'td left' }, [ '—' ])
				]));
				return;
			}
			var incident = entry.incident;
			var affected = [];
			var primary = incident.records[0] || {};
			incident.records.forEach(function(record) {
				if (record.scope != 'overall' && affected.indexOf(labels[record.scope] || record.scope) < 0)
					affected.push(labels[record.scope] || record.scope);
				if (record.service_impact)
					primary = record;
			});
			if (!affected.length)
				affected.push(_('All upstreams'));
			var duration = incident.service_impact ? incident.service_seconds : incident.uplink_seconds;
			var durationLabel = incident.service_impact
				? _('Clients offline: %s').format(formatDuration(duration))
				: _('Uplink affected: %s').format(formatDuration(duration));
			var recordLabel = incident.records.length == 1
				? _('1 outage record')
				: _('%d outage records').format(incident.records.length);
			incidentRows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left' }, [ formatDate(incident.started_at) ]),
				E('td', { 'class': 'td left' }, [ incident.service_impact
					? statusLabel(_('Router-wide'), 'warning', _('Clients lost verified internet access'))
					: statusLabel(_('Uplink only'), 'notice', _('Another uplink may have preserved internet access')) ]),
				E('td', { 'class': 'td left' }, [
					_('%s · %s').format(affected.join(', '), reasonLabel(primary.reason)),
					E('div', { 'class': 'cbi-section-descr' }, [ recordLabel ])
				]),
				E('td', { 'class': 'td right' }, [
					durationLabel,
					E('div', { 'class': 'cbi-section-descr' }, [ _('Incident span: %s').format(formatDuration(incident.ended_at - incident.started_at)) ])
				]),
				E('td', { 'class': 'td left' }, [ formatDate(incident.ended_at) ])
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
			activeIncidentView(data, stale, labels),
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
			E('div', { 'style': 'display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,22em),1fr));gap:.75em' }, uplinkCards),
			E('p', { 'class': 'cbi-section-descr' }, [
				_('Per-uplink availability is verified-internet time divided by that uplink’s link-up time. Overall availability uses router-on time.')
			]),
			E('h4', {}, [ _('Recent connectivity activity') ]),
			activity.length
				? E('div', { 'style': 'overflow-x:auto' }, [ E('table', { 'class': 'table' }, incidentRows) ])
				: E('p', { 'class': 'cbi-section-descr' }, [ _('No completed incidents or route changes have been recorded since the last reset.') ])
		]);
	}
});
