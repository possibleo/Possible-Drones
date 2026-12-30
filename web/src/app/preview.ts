import { Telemetry } from './drone.model';

export function startPreview(): void {
  const query = new URLSearchParams(location.search);
  const number = (name: string, fallback: number) => Number(query.get(name) ?? fallback);
  const send = (action: string, data?: unknown) => window.postMessage({ action, data });

  document.documentElement.style.background = query.has('snow')
    ? 'linear-gradient(#dfe9f2, #ffffff 55%, #e8edf0)'
    : 'linear-gradient(#5f9fd3, #c9dcea 48%, #6d7a5f 52%, #39442f)';

  send('show', {
    keys: { up: 'Space', down: 'Ctrl', view: 'V', light: 'L', vision: 'J', beacons: 'K', hands: 'G', home: 'H', pack: 'Backspace' },
    night: true,
    thermal: true,
    beacons: query.has('police'),
    labels: {
      ui_up: 'Up', ui_down: 'Down', ui_view: 'View', ui_light: 'Light', ui_vision: 'Vision', ui_beacons: 'Beacons', ui_hands: 'Put away', ui_home: 'Return home', ui_pack: 'Pack up',
      ui_height: 'Height', ui_speed: 'Speed', ui_distance: 'Distance', ui_condition: 'Condition',
      ui_returning: 'Returning home', ui_no_signal: 'No signal', ui_warn_zone: 'No-fly zone', ui_warn_landing: 'Battery empty, landing',
      ui_warn_signal: 'Signal lost, returning home', ui_warn_battery: 'Battery low, returning home', ui_warn_weak: 'Weak signal', ui_warn_low: 'Low battery',
    },
  });

  const started = performance.now();
  setInterval(() => {
    const t = (performance.now() - started) / 1000;
    send('telemetry', {
      height: 24.6 + Math.sin(t) * 2, speed: 10.6, climb: 0.4, distance: 112, heading: (38 + t * 6) % 360, home: 160 - t * 6,
      roll: Math.sin(t) * 12, tilt: -10, battery: number('battery', 0.72), signal: number('signal', 1), health: number('health', 100),
      zoom: number('zoom', 2), view: query.get('view') ?? 'fpv', vision: 'normal', light: true, beacons: true, returning: query.has('home'),
      warning: query.get('warning') ?? undefined,
    } satisfies Record<keyof Omit<Telemetry, 'zone'>, unknown>);
  }, 50);
  if (query.has('dead')) setTimeout(() => send('dead'), 200);
}
