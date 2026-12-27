import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { AppComponent } from '../app.component';
import { AppModule } from '../app.module';
import { AuthService } from '../core/auth/auth.service';

describe('Workforce screens', () => {
  let http: HttpTestingController;
  beforeEach(() => {
    TestBed.configureTestingModule({ imports: [AppModule], providers: [provideHttpClientTesting()] });
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify());

  async function open(path: string, permissions: string[]) {
    const auth = TestBed.inject(AuthService);
    auth.login('test@example.invalid', 'fixture').subscribe();
    http.expectOne('/api/v1/auth/login').flush({ ticket: 'fixture-ticket', setupKey: null });
    auth.verify('fixture-ticket', '123456').subscribe();
    http.expectOne('/api/v1/auth/verify').flush({
      accessToken: 'fixture', profile: { userId: 42, employeeId: 8, roles: [],
        grants: permissions.map(code => ({ code, dataScope: code.endsWith('.Own') ? 'Own' : 'All' })) },
    });
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    const router = TestBed.inject(Router);
    await router.navigateByUrl(path);
    await fixture.whenStable();
    return { fixture, page: fixture.nativeElement as HTMLElement, router };
  }

  it('denies direct access to employee creation with only Own read', async () => {
    const { router } = await open('/employees/new', ['Employee.Read.Own']);
    expect(router.url).toBe('/403');
  });

  it('keeps own-only bank and history links off a direct report profile', async () => {
    const auth = TestBed.inject(AuthService);
    auth.login('manager@example.invalid', 'fixture').subscribe();
    http.expectOne('/api/v1/auth/login').flush({ ticket: 'fixture-ticket', setupKey: null });
    auth.verify('fixture-ticket', '123456').subscribe();
    http.expectOne('/api/v1/auth/verify').flush({
      accessToken: 'fixture', profile: { userId: 42, employeeId: 8, roles: [], grants: [
        { code: 'Employee.Read.Team', dataScope: 'Team' },
        { code: 'History.Read', dataScope: 'Own' }, { code: 'Identity.Read', dataScope: 'Own' },
      ] },
    });
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    await TestBed.inject(Router).navigateByUrl('/employees/12');
    http.expectOne('/api/v1/employees/12').flush({ employeeId: 12, managerId: 8, firstName: 'Example' });
    await fixture.whenStable();
    const page = fixture.nativeElement as HTMLElement;
    expect(page.textContent).toContain('Example');
    expect(page.textContent).not.toContain('Employment history');
    expect(page.querySelector('a[href="/employees/12/bank"]')).toBeNull();
  });

  it('loads only scoped directory results and sends search and sort to the API', async () => {
    const { fixture, page } = await open('/employees', ['Employee.Read.Own']);
    const list = () => http.expectOne(req => req.url === '/api/v1/employees');
    const first = list();
    expect(first.request.params.get('pageSize')).toBe('20');
    first.flush({ total: 0, items: [] });
    await fixture.whenStable();
    expect(page.textContent).toContain('No records found');
    expect(page.textContent).not.toContain('Add employee');
    const input = page.querySelector<HTMLInputElement>('input[type=search]')!;
    input.value = 'Demo';
    input.dispatchEvent(new Event('input'));
    page.querySelector('form.tools')!.dispatchEvent(new Event('submit'));
    const next = list();
    expect(next.request.params.get('search')).toBe('Demo');
    next.flush({ total: 1, items: [{ employeeId: 8, firstName: 'Demo', lastName: 'Test' }] });
    await fixture.whenStable();
    expect(page.textContent).toContain('Demo Test');
    const select = page.querySelector<HTMLSelectElement>('select')!;
    select.value = 'Name';
    select.dispatchEvent(new Event('change'));
    const sorted = list();
    expect(sorted.request.params.get('sort')).toBe('Name');
    sorted.flush({ total: 0, items: [] });
  });

  it('hides location mutations for readers', async () => {
    const { fixture, page } = await open('/organisation/locations', ['Org.Read']);
    http.expectOne(r => r.url === '/api/v1/locations').flush({
      total: 1, items: [{ id: 1, code: 'LOC', name: 'Pune', city: 'Pune', stateCode: 'MH', isActive: true }],
    });
    await fixture.whenStable();
    expect(page.querySelector('table')?.textContent).toContain('Pune');
    expect(page.textContent).not.toContain('Add location');
    expect(page.textContent).not.toContain('Edit');
  });

  it('loads department creation independently of location fields', async () => {
    const { fixture, page } = await open('/organisation/departments', ['Org.Read','Org.Manage']);
    http.expectOne(r => r.url === '/api/v1/departments').flush({ total: 0, items: [] });
    page.querySelector<HTMLButtonElement>('.heading-row button')!.click();
    await fixture.whenStable();
    for (const field of ['code', 'name']) {
      const input = page.querySelector<HTMLInputElement>('[formControlName=' + field + ']')!;
      input.value = 'Engineering';
      input.dispatchEvent(new Event('input'));
    }
    page.querySelector('form')!.dispatchEvent(new Event('submit'));
    const request = http.expectOne({ method: 'POST', url: '/api/v1/departments' });
    expect(request.request.body).toEqual({ code: 'Engineering', name: 'Engineering', isActive: true, rowVer: undefined });
    request.flush({ id: 1 });
    http.expectOne(r => r.url === '/api/v1/departments').flush({ total: 0, items: [] });
  });

  it('preserves a masked account on a metadata edit without posting the mask', async () => {
    const { fixture, page } = await open('/employees/8/bank', ['Identity.Read', 'Identity.Manage']);
    http.expectOne(r => r.url.endsWith('/8/bank')).flush({
      id: 3, account: '••••2345', bankName: 'Example', ifsc: 'TEST', effectiveFrom: '2020-01-01', rowVer: 'AQIDBAUGBwg=',
    });
    await fixture.whenStable();
    expect(page.textContent).toContain('••••2345');
    expect(page.querySelector<HTMLInputElement>('input[type=password]')!.value).toBe('');
    page.querySelector('form')!.dispatchEvent(new Event('submit'));
    const update = http.expectOne({ method: 'PUT', url: '/api/v1/employees/8/bank' });
    expect(update.request.body.account).toBeNull();
    expect(update.request.body.rowVer).toBe('AQIDBAUGBwg=');
    update.flush({ id: 3 });
    http.expectOne(r => r.url.endsWith('/8/bank')).flush(null, { status: 404, statusText: 'Not found' });
  });

  it('shows released documents without upload or retirement for readers', async () => {
    const { fixture, page } = await open('/documents/employee/8', ['Document.Read']);
    http.expectOne(r => r.url.endsWith('/8/documents')).flush({ total: 1, items: [
      { employeeDocumentId: 9, documentType: 'Letter', releasedToEmployee: true, createdAtUtc: '2026-01-01T00:00:00' },
    ] });
    await fixture.whenStable();
    expect(page.textContent).toContain('Letter');
    expect(page.textContent).toContain('Download');
    expect(page.textContent).not.toContain('Retire');
    expect(page.querySelector('input[type=file]')).toBeNull();
  });
});
