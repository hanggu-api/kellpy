import tsParser from '@typescript-eslint/parser';
import tsPlugin from '@typescript-eslint/eslint-plugin';

export default [
  {
    ignores: [
      'dist/**',
      'node_modules/**',
      'src/worker.ts',
      'src/rideRoom.ts',
      'src/lib/mercadoPago*.ts',
      'src/lib/pagbank*.ts',
      'src/lib/paymentGateway.ts',
      'src/routes/mercadoPago*.ts',
      'src/routes/pagbank.ts',
      'src/scripts/create-pagbank-sandbox-account.ts',
    ],
  },
  {
    files: ['src/**/*.ts'],
    languageOptions: {
      parser: tsParser,
      parserOptions: { project: './tsconfig.json', tsconfigRootDir: import.meta.dirname },
    },
    plugins: { '@typescript-eslint': tsPlugin },
    rules: {
      ...tsPlugin.configs.recommended.rules,
      '@typescript-eslint/no-namespace': 'off',
      '@typescript-eslint/no-explicit-any': 'off',
      '@typescript-eslint/no-unused-vars': ['warn', { argsIgnorePattern: '^_' }],
    },
  },
  {
    files: ['src/**/*.test.ts'],
    languageOptions: {
      parserOptions: { project: null },
    },
  },
];
