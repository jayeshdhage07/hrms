import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { AppComponent } from '../../app.component';
import { AppModule } from '../../app.module';
import { AuthService } from '../../core/auth/auth.service';

describe('Payroll', () => {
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

  it('keeps salary setup behind configuration permission', async()=>{
    const {router}=await open('/payroll/structures',['Payslip.Read']);
    expect(router.url).toBe('/403');
  });

  it('shows only released documents returned by the scoped endpoint',async()=>{
    const {page,fixture}=await open('/payslips',['Payslip.Read']);
    http.expectOne(r=>r.url==='/api/v1/payroll/payslips').flush({total:1,items:[
      {id:7,employeeCode:'EMP09',net:7652,month:'2026-06-01',revision:2}
    ]});
    await fixture.whenStable();
    expect(page.textContent).toContain('EMP09');
    expect(page.textContent).toContain('Download PDF');
    expect(page.textContent).not.toContain('Create a draft');
  });

  it('keeps the checker action hidden for a maker',async()=>{
    const {page,fixture}=await open('/payroll/runs',['Payroll.Read','Payroll.Approve']);
    http.expectOne(r=>r.url==='/api/v1/payroll/runs').flush({total:1,items:[
      {id:4,month:'2026-06-01',paymentDate:'2026-06-30',state:'Calculated',revision:3,isMaker:true,net:7652}
    ]});
    await fixture.whenStable();
    Array.from(page.querySelectorAll('button')).find(b=>b.textContent.includes('Open v3'))!.click();
    await fixture.whenStable();
    http.expectOne(r=>r.url==='/api/v1/payroll/runs/4/members').flush({total:0,items:[]});
    expect(page.textContent).toContain('Another payroll administrator');
    expect(page.textContent).not.toContain('Approve');
  });

  it('submits a self declaration without choosing an employee',async()=>{
    const {page,fixture}=await open('/payroll/declarations',['Tax.Read','Tax.Submit']);
    const endpoint='/api/v1/payroll/declarations';
    http.expectOne(r=>r.url===endpoint).flush({total:0,items:[]});
    await fixture.whenStable();
    const submit = Array.from(page.querySelectorAll('button')).find(b=>b.textContent.includes('Submit for review'))!;
    submit.click();
    const request=http.expectOne({method:'POST',url:endpoint});
    expect(request.request.body.regime).toBe('New');
    expect(request.request.body.employeeId).toBeUndefined();
    request.flush({id:1,rowVer:'version'});
    http.expectOne(r=>r.url===endpoint).flush({total:0,items:[]});
  });
});
