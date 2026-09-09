import { describe, expect, it } from 'vitest';
import { loginSchema, parseBody, registerSchema } from './validation';

describe('request validation', () => {
  it('applies the client role by default during registration', () => {
    const result = parseBody(registerSchema, {
      name: 'Maria Silva',
      email: 'maria@example.com',
      password: 'secret123',
    });

    expect(result.error).toBeUndefined();
    expect(result.data).toMatchObject({ name: 'Maria Silva', role: 'CLIENT' });
  });

  it('rejects incomplete login data', () => {
    const result = parseBody(loginSchema, { identifier: 'x', password: '' });

    expect(result.data).toBeUndefined();
    expect(result.error).toBeTruthy();
  });

  it('rejects privilege escalation in public registration payloads', () => {
    const result = parseBody(registerSchema, {
      name: 'Motorista sem aprovacao',
      email: 'motorista@example.com',
      password: 'secret123',
      role: 'PROVIDER',
    });

    expect(result.data).toBeUndefined();
    expect(result.error).toBeTruthy();
  });
});
