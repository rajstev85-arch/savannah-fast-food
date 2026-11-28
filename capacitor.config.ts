import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'ke.co.savannah.fastfood',
  appName: 'Savannah Fast Food',
  webDir: 'www',
  bundledWebRuntime: false,
  backgroundColor: '#fff8eb',
  android: {
    backgroundColor: '#fff8eb'
  },
  ios: {
    contentInset: 'automatic'
  }
};

export default config;
