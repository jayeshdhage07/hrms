import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { AppComponent } from './app.component';
import { AppModule } from './app.module';
import { AuthService } from './core/auth/auth.service';

describe('HRMS shell', () => {
  beforeEach(() => {
    TestBed.configureTestingModule({
      imports: [AppModule],
      providers: [provideHttpClientTesting()],
    });
  });

  afterEach(() => TestBed.inject(HttpTestingController).verify());

  async function openDashboard() {
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    const router = TestBed.inject(Router);
    const auth = TestBed.inject(AuthService);
    const http = TestBed.inject(HttpTestingController);
    auth.login('user@example.invalid', 'fixture').subscribe();
    http.expectOne('/api/v1/auth/login').flush({ ticket: 'fixture-ticket', setupKey: null });
    auth.verify('fixture-ticket', '123456').subscribe();
    http.expectOne('/api/v1/auth/verify').flush({
      accessToken: 'fixture', profile: { userId: 1, roles: [], grants: [] },
    });
    await router.navigateByUrl('/');
    await fixture.whenStable();
    const page = fixture.nativeElement as HTMLElement;
    const request = http.expectOne({ url: '/api/v1/health', method: 'GET' });
    return { fixture, router, page, http, request };
  }

  it('redirects to the lazy dashboard and reports a healthy response', async () => {
    const { fixture, router, page, request } = await openDashboard();
    expect(router.url).toBe('/dashboard');
    expect(page.querySelector('h1')?.textContent).toBe('Dashboard');
    expect(page.textContent).toContain('Checking');
    request.flush('Healthy');
    await fixture.whenStable();
    expect(page.textContent).toContain('Connected');
  });

  it('distinguishes empty data from success', async () => {
    const { fixture, page, request } = await openDashboard();
    request.flush('');
    await fixture.whenStable();
    expect(page.textContent).toContain('No response data');
  });

  it('recovers from a failed probe and avoids duplicate requests', async () => {
    const { fixture, page, http, request } = await openDashboard();
    request.flush('Unavailable', { status: 503, statusText: 'Service unavailable' });
    await fixture.whenStable();
    expect(page.textContent).toContain('Unavailable');
    const refresh = page.querySelector<HTMLButtonElement>('section button')!;
    refresh.click();
    refresh.click();
    http.expectOne('/api/v1/health').flush('Healthy');
    await fixture.whenStable();
    expect(page.textContent).toContain('Connected');
  });

  it('exposes the navigation state to keyboard users', async () => {
    const { fixture, page, request } = await openDashboard();
    request.flush('Healthy');
    const toggle = page.querySelector<HTMLButtonElement>('button[aria-controls]')!;
    toggle.click();
    await fixture.whenStable();
    expect(toggle.getAttribute('aria-expanded')).toBe('true');
    toggle.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    await fixture.whenStable();
    expect(toggle.getAttribute('aria-expanded')).toBe('false');
  });
});
