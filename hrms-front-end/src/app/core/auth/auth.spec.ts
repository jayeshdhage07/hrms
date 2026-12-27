import { HttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { AppModule } from '../../app.module';
import { AppComponent } from '../../app.component';
import { AuthService } from './auth.service';

describe('Authentication and access', () => {
  let auth: AuthService;
  let http: HttpTestingController;
  let router: Router;
  let client: HttpClient;
  const denied = { status: 401, statusText: 'Unauthorized' };
  const session = (accessToken: string, codes: string[] = []) => ({
    accessToken,
    profile: { userId: 5, roles: [], grants: codes.map(code => ({ code, dataScope: 'All' })) },
  });

  beforeEach(() => {
    TestBed.configureTestingModule({ imports: [AppModule], providers: [provideHttpClientTesting()] });
    auth = TestBed.inject(AuthService);
    http = TestBed.inject(HttpTestingController);
    router = TestBed.inject(Router);
    client = TestBed.inject(HttpClient);
  });
  afterEach(() => http.verify());

  it('requires verification and clears the session even on a failed logout', () => {
    auth.login('demo@example.invalid', 'fixture').subscribe();
    http.expectOne('/api/v1/auth/login').flush({ ticket: 'test', setupKey: null });
    expect(auth.token()).toBeUndefined();
    auth.verify('test', '123456').subscribe();
    http.expectOne('/api/v1/auth/verify').flush(session('second'));
    expect(auth.token()).toBe('second');
    auth.logout().subscribe({ error: () => undefined });
    expect(auth.token()).toBeUndefined();
    http.expectOne('/api/v1/auth/logout').flush({}, { status: 503, statusText: 'Offline' });
    auth.restore().subscribe(signedIn => expect(signedIn).toBe(false));
    http.expectOne('/api/v1/auth/logout').flush(null);
  });

  const setupKey = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';

  async function showChallenge(key: string | null) {
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await router.navigateByUrl('/auth/login');
    await fixture.whenStable();
    const page = fixture.nativeElement as HTMLElement;
    const fill = (selector: string, value: string) => {
      const input = page.querySelector<HTMLInputElement>(selector)!;
      input.value = value;
      input.dispatchEvent(new Event('input'));
    };
    fill('input[type=email]', 'demo+hr@example.invalid');
    fill('input[type=password]', 'fixture');
    page.querySelector('form')!.dispatchEvent(new Event('submit'));
    http.expectOne('/api/v1/auth/login').flush({ ticket: 'ticket', setupKey: key });
    await fixture.whenStable();
    return { fixture, page, fill };
  }

  it('renders the Android enrollment QR locally and clears it before showing recovery codes', async () => {
    const { fixture, page, fill } = await showChallenge(setupKey);
    expect(auth.token()).toBeUndefined();
    expect(page.textContent).toContain('Google Authenticator');
    expect(page.textContent).not.toContain(setupKey);
    const { default: qr } = await import('qrcode');
    const expected = await qr.toString(
      'otpauth://totp/HRMS:demo%2Bhr%40example.invalid?secret=' + setupKey +
      '&issuer=HRMS&algorithm=SHA1&digits=6&period=30',
      { type: 'svg', margin: 4, errorCorrectionLevel: 'M' },
    );
    await vi.waitFor(() => expect(page.querySelector('img.qr')).toBeTruthy());
    const image = page.querySelector<HTMLImageElement>('img.qr')!;
    expect(image.src).toBe('data:image/svg+xml;charset=utf-8,' + encodeURIComponent(expected));
    const toggle = page.querySelector<HTMLButtonElement>('.manual')!;
    toggle.click();
    await fixture.whenStable();
    expect(page.querySelector('.setup')?.textContent).toBe(setupKey);
    toggle.click();
    await fixture.whenStable();
    expect(page.querySelector('.setup')).toBeNull();
    fill('input[autocomplete=one-time-code]', '123456');
    page.querySelector('form')!.dispatchEvent(new Event('submit'));
    const verify = http.expectOne('/api/v1/auth/verify');
    expect(verify.request.body).toEqual({ticket: 'ticket', code: '123456'});
    verify.flush({...session('verified'), recoveryCodes: ['one-time']});
    await fixture.whenStable();
    expect(page.querySelector('img.qr')).toBeNull();
    expect(page.querySelector('.setup')).toBeNull();
    expect(page.querySelector('.recovery')?.textContent).toContain('one-time');
    expect(auth.token()).toBe('verified');
  });

  it('allows manual setup after an image error and removes both options on restart', async () => {
    const { fixture, page } = await showChallenge(setupKey);
    await vi.waitFor(() => expect(page.querySelector('img.qr')).toBeTruthy());
    page.querySelector('img.qr')!.dispatchEvent(new Event('error'));
    await fixture.whenStable();
    expect(page.querySelector('.setup')).toBeNull();
    page.querySelector<HTMLButtonElement>('.manual')!.click();
    await fixture.whenStable();
    expect(page.querySelector('.setup')?.textContent).toBe(setupKey);
    page.querySelector<HTMLButtonElement>('form button[type=button]')!.click();
    await fixture.whenStable();
    expect(page.querySelector('input[type=password]')).toBeTruthy();
    expect(page.querySelector('img.qr, .setup, [role=timer]')).toBeNull();
  });

  it('expires the QR and key after five minutes without sending another request', async () => {
    vi.useFakeTimers({ toFake: ['Date', 'setInterval', 'clearInterval'] });
    try {
      const { fixture, page } = await showChallenge(setupKey);
      await vi.waitFor(() => expect(page.querySelector('img.qr')).toBeTruthy());
      expect(page.querySelector('[role=timer]')?.textContent).toContain('5:00');
      vi.advanceTimersByTime(299000);
      fixture.detectChanges();
      expect(page.querySelector('[role=timer]')?.textContent).toContain('0:01');
      vi.advanceTimersByTime(1000);
      fixture.detectChanges();
      expect(page.querySelector('img.qr, .manual, [role=timer]')).toBeNull();
      expect(page.textContent).toContain('Setup expired');
      expect(page.querySelector('input[type=password]')).toBeTruthy();
    } finally {
      vi.useRealTimers();
    }
  });

  it('never shows setup for a returning user and accepts a recovery code', async () => {
    const { page, fill } = await showChallenge(null);
    expect(page.querySelector('img.qr, .manual, [role=timer]')).toBeNull();
    const code = 'ABCD'.repeat(8);
    fill('input[autocomplete=one-time-code]', code);
    page.querySelector('form')!.dispatchEvent(new Event('submit'));
    const verify = http.expectOne('/api/v1/auth/verify');
    expect(verify.request.body).toEqual({ ticket: 'ticket', code });
    verify.flush({}, denied);
  });

  it('keeps personal privacy requests separate from the officer queue', async () => {
    signIn();
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await router.navigateByUrl('/privacy/requests');
    await fixture.whenStable();
    http.expectOne('/api/v1/privacy/notice').flush({version:'Draft'});
    http.expectOne('/api/v1/privacy/requests?pageNumber=1&pageSize=20').flush({total:0,items:[]});
    await fixture.whenStable();
    expect(fixture.nativeElement.textContent).toContain('No cases yet');
    await router.navigateByUrl('/privacy/queue');
    expect(router.url).toBe('/403');
  });

  function signIn(codes: string[] = []) {
    auth.login('hr@example.invalid', 'fixture').subscribe();
    const request = http.expectOne('/api/v1/auth/login');
    expect(request.request.headers.has('Authorization')).toBe(false);
    request.flush({ ticket: 'fixture-ticket', setupKey: null });
    auth.verify('fixture-ticket', '123456').subscribe();
    const verify = http.expectOne('/api/v1/auth/verify');
    expect(verify.request.headers.has('Authorization')).toBe(false);
    verify.flush(session('first', codes));
  }

  it('sends no bearer token to external destinations and never refreshes a failed login', () => {
    signIn();
    client.get('https://other.example.invalid/api/v1/users').subscribe();
    const outside = http.expectOne('https://other.example.invalid/api/v1/users');
    expect(outside.request.headers.has('Authorization')).toBe(false);
    outside.flush([]);
    let failed = false;
    auth.login('hr@example.invalid', 'bad').subscribe({ error: () => { failed = true; } });
    http.expectOne('/api/v1/auth/login').flush({}, denied);
    expect(failed).toBe(true);
  });

  it('shares one rotation across simultaneous 401s and retries each request once', () => {
    signIn();
    const endpoint = '/api/v1/users';
    let successes = 0;
    for (let i = 0; i < 3; i++) client.get(endpoint).subscribe(() => successes++);
    const originals = http.match(endpoint);
    expect(originals.length).toBe(3);
    originals.forEach(req => expect(req.request.headers.get('Authorization')).toBe('Bearer first'));
    originals[0].flush({}, denied);
    originals[1].flush({}, denied);
    const refresh = http.expectOne('/api/v1/auth/refresh');
    expect(refresh.request.headers.has('Authorization')).toBe(false);
    refresh.flush(session('rotated'));
    originals[2].flush({}, denied);
    const retries = http.match(endpoint);
    expect(retries.length).toBe(3);
    retries.forEach(req => {
      expect(req.request.headers.get('Authorization')).toBe('Bearer rotated');
      req.flush([]);
    });
    expect(successes).toBe(3);
  });

  it('clears the in-memory session on a rejected refresh', () => {
    signIn();
    auth.refresh().subscribe({ error: () => undefined });
    http.expectOne('/api/v1/auth/refresh').flush({}, denied);
    expect(auth.token()).toBeUndefined();
    expect(auth.profile()).toBeUndefined();
  });

  it('restores once on direct navigation and redirects anonymous users to sign in', async () => {
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    const navigation = router.navigateByUrl('/dashboard');
    await vi.waitFor(() => http.expectOne('/api/v1/auth/refresh').flush({}, denied));
    await navigation;
    await fixture.whenStable();
    expect(router.url).toBe('/auth/login');
    expect(fixture.nativeElement.querySelector('nav')).toBeNull();
    expect(fixture.nativeElement.querySelector('input[type=password]')).toBeTruthy();
  });

  it('filters navigation with the directive and denies a direct link without the grant', async () => {
    signIn(['User.Manage']);
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await router.navigateByUrl('/access/roles');
    await fixture.whenStable();
    const page = fixture.nativeElement as HTMLElement;
    expect(router.url).toBe('/403');
    expect(page.querySelector('a[href="/access/users"]')).toBeTruthy();
    expect(page.querySelector('a[href="/access/roles"]')).toBeNull();
    expect(page.textContent).toContain('Access denied');
  });

  it('opens the permitted access page and displays an empty state', async () => {
    signIn(['User.Manage']);
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await router.navigateByUrl('/access/users');
    await fixture.whenStable();
    const list = http.expectOne('/api/v1/users?pageNumber=1&pageSize=20');
    expect(list.request.headers.get('Authorization')).toBe('Bearer first');
    list.flush({ total: 0, items: [] });
    await fixture.whenStable();
    expect(fixture.nativeElement.textContent).toContain('No records found');
  });

  it('uses the fragment token only in the reset request body', async () => {
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await router.navigateByUrl('/auth/reset-password#token=fixture');
    await fixture.whenStable();
    const page = fixture.nativeElement as HTMLElement;
    const input = page.querySelector<HTMLInputElement>('input[type=password]')!;
    input.value = 'a long test passphrase';
    input.dispatchEvent(new Event('input'));
    page.querySelector('form')!.dispatchEvent(new Event('submit'));
    const reset = http.expectOne('/api/v1/auth/reset-password');
    expect(reset.request.body).toEqual({ token: 'fixture', newPassword: input.value });
    reset.flush(null);
    await fixture.whenStable();
    expect(router.url).toBe('/auth/login');
  });

  it('navigates once to reauth login when the API requires recent authentication', () => {
    signIn();
    const nav = vi.spyOn(router, 'navigateByUrl').mockResolvedValue(true);
    client.post('/api/v1/roles', { name: 'Trial' }).subscribe({ error: () => undefined });
    http.expectOne('/api/v1/roles').flush({}, {
      status: 403, statusText: 'Forbidden', headers: { 'X-Hrms-Reauthenticate': 'required' },
    });
    expect(nav).toHaveBeenCalledTimes(1);
    expect(nav).toHaveBeenCalledWith('/auth/login?reauth=1');
    expect(auth.token()).toBeUndefined();
  });

  it('restricts Privacy.Manage, Org.Read and Org.Manage role toggles to All scope', async () => {
    signIn(['Role.Manage']);
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await router.navigateByUrl('/access/roles/9');
    await fixture.whenStable();
    http.expectOne('/api/v1/roles/9').flush({ roleId: 9, name: 'Analyst', rowVer: 'AQIDBAUGBwg=', grants: [] });
    await fixture.whenStable();
    http.expectOne('/api/v1/permissions?pageNumber=1&pageSize=20').flush({
      total: 4,
      items: [
        { permissionId: 1, code: 'Privacy.Manage' },
        { permissionId: 2, code: 'Org.Read' },
        { permissionId: 3, code: 'Org.Manage' },
        { permissionId: 4, code: 'Exit.Read' },
      ],
    });
    await fixture.whenStable();
    const page = fixture.nativeElement as HTMLElement;
    for (const code of ['Privacy.Manage', 'Org.Read', 'Org.Manage']) {
      expect(page.querySelector(`input[aria-label="${code} Own"]`)).toBeNull();
      expect(page.querySelector(`input[aria-label="${code} Team"]`)).toBeNull();
      expect(page.querySelector(`input[aria-label="${code} All"]`)).toBeTruthy();
    }
    expect(page.querySelector('input[aria-label="Exit.Read Own"]')).toBeTruthy();
  });
});
