import { ChangeDetectionStrategy, Component, computed, DestroyRef, inject, isDevMode, signal } from '@angular/core';
import { DroneKey, NuiMessage, ShowPayload, Telemetry } from './drone.model';
import { StaticNoise } from './static-noise';

const COMPASS_SPAN = 90;
const POINTS: Record<number, string> = { 0: 'N', 45: 'NE', 90: 'E', 135: 'SE', 180: 'S', 225: 'SW', 270: 'W', 315: 'NW' };
const KEY_ORDER: DroneKey[] = ['up', 'down', 'view', 'light', 'vision', 'beacons', 'hands', 'home', 'pack'];
const URGENT = new Set(['signal', 'battery', 'landing', 'zone']);

@Component({
  selector: 'app-root',
  imports: [StaticNoise],
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './app.html',
})
export class App {
  protected readonly show = signal<ShowPayload | null>(null);
  protected readonly data = signal<Telemetry | null>(null);
  protected readonly dead = signal(false);
  protected readonly knock = signal(0);

  protected readonly throughLens = computed(() => this.data()?.view === 'fpv');

  protected readonly noise = computed(() => {
    if (this.dead()) return 1;
    const d = this.data();
    if (!d || d.view === 'pilot') return 0;
    return Math.min(0.6, Math.max(0, 0.45 - d.signal) * 1.2);
  });

  protected readonly bars = computed(() => Math.ceil((this.data()?.signal ?? 0) * 4));

  protected readonly batteryTone = computed(() => {
    const battery = this.data()?.battery ?? 1;
    return battery < 0.15 ? 'text-danger' : battery < 0.3 ? 'text-warning' : 'text-scene';
  });

  protected readonly urgent = computed(() => URGENT.has(this.data()?.warning ?? ''));

  protected readonly compass = computed(() => {
    const heading = this.data()?.heading ?? 0;
    const marks = [];
    for (let step = Math.ceil((heading - COMPASS_SPAN / 2) / 15) * 15; step <= heading + COMPASS_SPAN / 2; step += 15) {
      const degrees = ((step % 360) + 360) % 360;
      const across = (step - heading) / COMPASS_SPAN;
      marks.push({
        id: degrees,
        left: 50 + across * 100,
        fade: 1 - Math.pow(Math.abs(across) * 2, 3),
        label: POINTS[degrees] ?? '',
      });
    }
    return marks;
  });

  protected readonly homeMark = computed(() => {
    const home = this.data()?.home ?? 0;
    return 50 + Math.max(-0.5, Math.min(0.5, home / COMPASS_SPAN)) * 100;
  });

  protected readonly hints = computed(() => {
    const show = this.show();
    if (!show) return [];
    return KEY_ORDER.filter((key) => (key !== 'vision' || show.night || show.thermal) && (key !== 'beacons' || show.beacons))
      .filter((key) => show.keys[key])
      .map((key) => ({ key: show.keys[key]!, label: show.labels[`ui_${key}`] ?? key, on: this.isOn(key) }));
  });

  constructor() {
    const listen = (event: MessageEvent<NuiMessage>) => this.receive(event.data);
    window.addEventListener('message', listen);
    inject(DestroyRef).onDestroy(() => window.removeEventListener('message', listen));

    if (isDevMode() && !('invokeNative' in window)) void import('./preview').then((m) => m.startPreview());
  }

  protected text(key: string): string {
    return this.show()?.labels[key] ?? '';
  }

  protected whole(value: number): string {
    return Math.round(value).toString();
  }

  private isOn(key: DroneKey): boolean {
    const d = this.data();
    if (!d) return false;
    if (key === 'light') return d.light;
    if (key === 'beacons') return d.beacons;
    if (key === 'home') return d.returning;
    return key === 'vision' && d.vision !== 'normal';
  }

  private receive(message: NuiMessage): void {
    switch (message?.action) {
      case 'show':
        this.dead.set(false);
        this.knock.set(0);
        this.show.set(message.data);
        break;
      case 'telemetry':
        this.data.set(message.data);
        break;
      case 'impact':
        this.knock.update((n) => n + 1);
        break;
      case 'dead':
        this.dead.set(true);
        break;
      case 'hide':
        this.show.set(null);
        this.data.set(null);
        this.dead.set(false);
        break;
    }
  }
}
