const sharedColors = {
  primary: '#2D5A27',
  accent: '#FF6B35',
  success: '#4CD964',
  notification: '#FF3B30',
};

export const DarkTheme = {
  ...sharedColors,
  background: '#121212',
  card: '#1E1E1E',
  text: '#FFFFFF',
  textSecondary: '#B0B0B0',
  border: '#333333',
};

export const LightTheme = {
  ...sharedColors,
  background: '#F2F2F7',
  card: '#FFFFFF',
  text: '#000000',
  textSecondary: '#636366',
  border: '#C6C6C8',
};

export const Colors = DarkTheme; // Default
