import { describe, expect, it } from 'vitest';
import { cancellationFee } from './cancellationPolicy';

describe('cancellation policy', () => {
  it('does not charge before a driver accepts', () => {
    expect(cancellationFee('PENDING', 'CLIENT')).toBe(0);
    expect(cancellationFee('OFFERED', 'CLIENT')).toBe(0);
  });

  it('charges the pilot fee only after acceptance', () => {
    expect(cancellationFee('ACCEPTED', 'CLIENT')).toBe(2);
    expect(cancellationFee('ARRIVED', 'CLIENT')).toBe(2);
    expect(cancellationFee('IN_PROGRESS', 'CLIENT')).toBe(5);
  });

  it('does not charge the driver or admin', () => {
    expect(cancellationFee('IN_PROGRESS', 'PROVIDER')).toBe(0);
    expect(cancellationFee('IN_PROGRESS', 'ADMIN')).toBe(0);
  });
});
