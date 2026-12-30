import { defineConfig } from '@neon/config/v1'

export default defineConfig({
  auth: true,
  buckets: { closet: {} },
  functions: {
    api: { name: 'CLO API', source: 'src/index.ts' },
  },
})
