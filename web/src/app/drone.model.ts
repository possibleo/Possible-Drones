export type DroneView = 'fpv' | 'chase' | 'pilot';
export type DroneVision = 'normal' | 'night' | 'thermal';
export type DroneWarning = 'zone' | 'landing' | 'signal' | 'battery' | 'weak' | 'low';
export type DroneKey = 'up' | 'down' | 'view' | 'light' | 'vision' | 'beacons' | 'hands' | 'home' | 'pack';

export interface Telemetry {
  height: number;
  speed: number;
  climb: number;
  distance: number;
  heading: number;
  home: number;
  roll: number;
  tilt: number;
  battery: number;
  signal: number;
  health: number;
  zoom: number;
  view: DroneView;
  vision: DroneVision;
  light: boolean;
  beacons: boolean;
  returning: boolean;
  warning?: DroneWarning;
  zone?: string;
}

export interface ShowPayload {
  keys: Partial<Record<DroneKey, string>>;
  night: boolean;
  thermal: boolean;
  beacons: boolean;
  labels: Record<string, string>;
}

export type NuiMessage =
  | { action: 'show'; data: ShowPayload }
  | { action: 'telemetry'; data: Telemetry }
  | { action: 'impact'; data: number }
  | { action: 'dead' }
  | { action: 'hide' };
