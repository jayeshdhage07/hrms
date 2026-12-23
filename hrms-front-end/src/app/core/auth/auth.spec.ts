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

  function signIn(codes: string[] = []) {
    auth.login('hr@example.invalid', 'fixture').subscribe();
    const request = http.expectOne('/api/v1/auth/login');
    expect(request.request.headers.has('Authorization')).toBe(false);
    request.flush(session('first', codes));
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
});
