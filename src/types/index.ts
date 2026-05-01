export interface ChecklistItem {
  id: string;
  title: string;
  category: string;
  completed: boolean;
}

export interface GPXPoint {
  latitude: number;
  longitude: number;
  elevation?: number;
  time?: string;
}

export interface GPXData {
  name: string;
  tracks: GPXPoint[][];
  waypoints: {
    latitude: number;
    longitude: number;
    name?: string;
    desc?: string;
  }[];
}
