import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { Auth0ClientService } from '@auth0/auth0-angular';
import { AppComponent } from '../../app.component';
import { AppModule } from '../../app.module';
import { AuthService } from './auth.service';

describe('Auth0 Universal Login', () => {
  // Keep the Angular SDK and its redirect handling real. Substitute the network client.
  function clientFixture() {
    return {
      checkSession: vi.fn(async () => undefined),
      loginWithRedirect: vi.fn(async () => undefined),
      handleRedirectCallback: vi.fn(async () => ({ appState: { target: '/auth/login' } })),
      logout: vi.fn(async () => undefined),
      isAuthenticated: vi.fn(async () => false),
      getUser: vi.fn(async () => ({ name: 'Test User', email: 'user@example.invalid', sub: 'private-id' })),
    };
  }
  let client: ReturnType<typeof clientFixture>;
  let router: Router;
  let http: HttpTestingController;

  beforeEach(() => {
    client = clientFixture();
    TestBed.configureTestingModule({ imports: [AppModule], providers: [provideHttpClientTesting()] });
    TestBed.overrideProvider(Auth0ClientService, { useValue: client });
    router = TestBed.inject(Router);
    http = TestBed.inject(HttpTestingController);
  });

  afterEach(() => {
    window.history.replaceState(null, '', '/');
    http.verify();
  });

  async function open(url = '/auth/login') {
    window.history.replaceState(null, '', url);
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await router.navigateByUrl(url);
    await fixture.whenStable();
    const page = fixture.nativeElement as HTMLElement;
    const button = (name: string) => [...page.querySelectorAll('button')].find(b => b.textContent.trim() === name)!;
    return { fixture, page, button };
  }

  it('uses the SDK for login and signup without submitting HRMS credentials', async () => {
    const { button, fixture } = await open();
    button('Continue with Auth0').click();
    await fixture.whenStable();
    expect(client.loginWithRedirect).toHaveBeenCalledWith({
      appState: { target: '/auth/login' }, authorizationParams: {},
    });
    button('Sign up with Auth0').click();
    expect(client.loginWithRedirect).toHaveBeenLastCalledWith({
      appState: { target: '/auth/login' }, authorizationParams: { screen_hint: 'signup' },
    });
    expect(TestBed.inject(AuthService).token()).toBeUndefined();
  });

  it('finishes a root callback, displays selected profile fields and logs out via the SDK', async () => {
    client.isAuthenticated.mockResolvedValue(true);
    const { page, button } = await open('/?code=fixture&state=test');
    expect(client.handleRedirectCallback).toHaveBeenCalledTimes(1);
    expect(client.checkSession).not.toHaveBeenCalled();
    expect(router.url).toBe('/auth/login');
    await vi.waitFor(() => expect(page.textContent).toContain('user@example.invalid'));
    expect(page.textContent).toContain('Test User');
    expect(page.textContent).not.toContain('private-id');
    expect(page.querySelector('nav')).toBeNull();
    expect(TestBed.inject(AuthService).profile()).toBeUndefined();
    button('Sign out of Auth0').click();
    expect(client.logout).toHaveBeenCalledWith({ logoutParams: { returnTo: window.location.origin } });
  });

  it('returns to HRMS login on provider error without exposing provider details', async () => {
    client.handleRedirectCallback.mockRejectedValue(new Error('private details'));
    const { page } = await open('/?error=access_denied&state=test');
    expect(router.url).toBe('/auth/login');
    expect(page.textContent).toContain('Auth0 could not complete');
    expect(page.textContent).not.toContain('private details');
    expect(page.querySelector('input[type=password]')).toBeTruthy();
  });

  it('keeps local password login available when the SDK redirect fails', async () => {
    client.loginWithRedirect.mockRejectedValue(new Error('private details'));
    const { page, button } = await open();
    button('Continue with Auth0').click();
    await vi.waitFor(() => expect(page.textContent).toContain('Auth0 could not complete'));
    expect(page.textContent).not.toContain('private details');
    expect(button('Sign in').disabled).toBe(false);
    expect(button('Continue with Auth0').disabled).toBe(false);
  });

  it('explains a missing tenant connection without echoing the error description', async () => {
    client.handleRedirectCallback.mockRejectedValue(new Error('no connections enabled for the client: private details'));
    const { page } = await open('/?error=invalid_request&state=test');
    expect(page.textContent).toContain('enable a login connection');
    expect(page.textContent).not.toContain('private details');
    expect(page.querySelector('input[type=password]')).toBeTruthy();
  });

  it('still requires an HRMS session for the default dashboard with an Auth0 profile', async () => {
    client.isAuthenticated.mockResolvedValue(true);
    const { page } = await open();
    expect(page.textContent).toContain('Auth0 profile');
    const navigation = router.navigateByUrl('/');
    await vi.waitFor(() => http.expectOne('/api/v1/auth/refresh').flush({}, { status: 401, statusText: 'Unauthorized' }));
    await navigation;
    expect(router.url).toBe('/auth/login');
    expect(TestBed.inject(AuthService).token()).toBeUndefined();
  });
});
