import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { AppComponent } from '../../app.component';
import { AppModule } from '../../app.module';
import { AuthService } from '../../core/auth/auth.service';

describe('Exit and reporting workflows', () => {
  let http: HttpTestingController;
  beforeEach(() => {
    TestBed.configureTestingModule({ imports: [AppModule], providers: [provideHttpClientTesting()] });
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify());

  async function open(path: string, permissions: string[]) {
    const auth = TestBed.inject(AuthService);
    auth.login('demo@example.invalid', 'fixture').subscribe();
    http.expectOne('/api/v1/auth/login').flush({ ticket: 'fixture-ticket', setupKey: null });
    auth.verify('fixture-ticket', '123456').subscribe();
    http.expectOne('/api/v1/auth/verify').flush({
      accessToken: 'fixture', profile: { userId: 42, employeeId: 8, roles: [],
        grants: permissions.map(code => ({ code, dataScope: 'All' })) },
    });
    const fixture = TestBed.createComponent(AppComponent);
    fixture.detectChanges();
    const router = TestBed.inject(Router);
    await router.navigateByUrl(path);
    await fixture.whenStable();
    return { fixture, page: fixture.nativeElement as HTMLElement, router };
  }


  it('renders permission-scoped dashboard metrics',async()=>{
    const {fixture,page}=await open('/dashboard',['Report.Workforce']);
    http.expectOne('/api/v1/health').flush('Healthy');
    http.expectOne('/api/v1/dashboard').flush([
      {label:'Headcount',value:42,link:'/reports/headcount',unit:'',series:''},
      {label:'Pune',value:12,link:'/reports/headcount',unit:'',series:'Workforce'}
    ]);
    await fixture.whenStable();
    expect(page.textContent).toContain('Pune');
    expect(page.textContent).toContain('42');
    expect(page.textContent).not.toContain('Net payroll');
  });

  it('restricts analytics and hides export without an additional grant',async()=>{
    const {fixture,page}=await open('/reports/attrition',['Report.Workforce']);
    http.expectOne(r=>r.url==='/api/v1/reports/attrition').flush({total:1,items:[
      {label:'Nashik',department:'Tech',departed:2,opening:20,closing:20,attrition:10}
    ]});
    await fixture.whenStable();
    expect(page.textContent).toContain('10.00%');
    expect(page.textContent).not.toContain('Export all');
  });

  it('submits a resignation without trusting a client employee ID',async()=>{
    const {fixture,page}=await open('/exits/request',['Exit.Request','Exit.Read']);
    const date=page.querySelector('input[type=date]') as HTMLInputElement;
    date.value='2099-02-20';
    date.dispatchEvent(new Event('input'));
    await fixture.whenStable();
    Array.from(page.querySelectorAll('button')).find(b=>b.textContent.includes('Submit resignation'))!.click();
    const req=http.expectOne({url:'/api/v1/exits',method:'POST'});
    expect(req.request.body.employeeId).toBeUndefined();
    expect(req.request.body.proposed).toBe('2099-02-20');
    req.flush({id:10});
    await fixture.whenStable();
    http.expectOne('/api/v1/exits/10').flush({id:10,stage:'Submitted',isSelf:true,noticeDays:30,employeeCode:'EMP01'});
    await fixture.whenStable();
    expect(page.textContent).toContain('Withdraw resignation');
  });

  it('blocks audit history for unprivileged employees',async()=>{
    const {router}=await open('/audit/events',['Exit.Read']);
    expect(router.url).toBe('/403');
  });

  it('shows audit times in IST without unapproved event payloads',async()=>{
    const {page,fixture}=await open('/audit/events/12',['Audit.Read']);
    http.expectOne('/api/v1/audit/events/12').flush({
      id:12,action:'Approve',entityName:'PayrollRun',entityId:1,userId:4,occurredAtUtc:'2026-06-01T23:00:00',details:'private'
    });
    await fixture.whenStable();
    expect(page.textContent).toContain('Jun 2, 2026');
    expect(page.textContent).not.toContain('private');
  });
});
