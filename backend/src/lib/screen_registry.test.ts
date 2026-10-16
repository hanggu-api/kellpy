import { describe, expect, it } from 'vitest';
import { defaultScreenLayout, isAllowedScreenAction, SCREEN_REGISTRY, screenDefinition } from './screen_registry';

describe('screen registry', () => {
  it('registers each Flutter route with a unique key', () => {
    const keys = SCREEN_REGISTRY.map(({ key }) => key);
    expect(new Set(keys).size).toBe(keys.length);
    expect(keys).toContain('provider_profile');
    expect(keys).toContain('client_card_registration');
  });

  it('allows public reads only for login and registration screens', () => {
    expect(SCREEN_REGISTRY.filter((screen) => screen.publicRead).map(({ key }) => key))
      .toEqual(['login', 'register']);
  });

  it('keeps native registration fields and Stripe consent on the register screen', () => {
    expect(screenDefinition('register')?.nativeContentRequired).toBe(true);
  });

  it('accepts only per-screen action IDs from the registry', () => {
    expect(isAllowedScreenAction('provider_profile', 'provider.profile.save')).toBe(true);
    expect(isAllowedScreenAction('provider_profile', 'ride.create')).toBe(false);
    expect(isAllowedScreenAction('provider_profile', 'https://evil.example')).toBe(false);
    expect(screenDefinition('unregistered_screen')).toBeUndefined();
  });

  it('allows every client profile and payment action wired by Flutter', () => {
    expect(isAllowedScreenAction('client_profile', 'navigation.client.home')).toBe(true);
    expect(isAllowedScreenAction('client_wallet', 'wallet.pix.pay')).toBe(true);
    expect(isAllowedScreenAction('client_card_registration', 'wallet.card.register')).toBe(true);
  });

  it('provides a valid native-content fallback for every registered route', () => {
    for (const screen of SCREEN_REGISTRY) {
      const layout = defaultScreenLayout(screen.key);
      expect(layout?.blocks.map((block) => block.type)).toEqual(['screen_title', 'native_content']);
    }
  });
});