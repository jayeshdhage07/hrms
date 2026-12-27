import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { AppComponent } from '../../app.component';
import { AppModule } from '../../app.module';
import { AuthService } from '../../core/auth/auth.service';
import { istDate, show } from './pages';

describe('Attendance and leave', () => {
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

  it('uses IST for month boundaries and decodes weekly offs', () => {
    expect(istDate(new Date('2024-02-29T20:00:00Z'))).toBe('2024-03-01');
    expect(show('weeklyOffMask',96)).toBe('Sat, Sun');
  });

  it('denies CSV import to a read-only user', async () => {
    const {router} = await open('/attendance/imports',['Attendance.Read']);
    expect(router.url).toBe('/403');
  });

  it('drills into the scoped calendar without showing leave reasons', async () => {
    const {fixture,page} = await open('/leave/calendar',['Leave.Calendar']);
    const month = istDate().slice(0,7);
    const workDate = month+'-05T00:00:00';
    http.expectOne(r=>r.url==='/api/v1/leave/calendar/summary').flush({total:1,items:[
      {workDate,people:2,onLeave:1,holidays:0,weeklyOffs:0}
    ]});
    const list = ()=>http.expectOne(r=>r.url==='/api/v1/leave/calendar');
    list().flush({total:0,items:[]});
    await fixture.whenStable();
    const day = page.querySelector<HTMLButtonElement>('.month button')!;
    expect(day.textContent).toContain('1 on leave');
    day.click();
    const details = list();
    expect(details.request.params.get('day')).toBe(month+'-05');
    details.flush({total:1,items:[{workDate,employeeCode:'E1',morning:true,reason:'Private test'}]});
    await fixture.whenStable();
    expect(page.textContent).toContain('E1');
    expect(page.textContent).not.toContain('Private test');
  });

  it('loads the month and displays only the permitted navigation', async () => {
    const {page,fixture} = await open('/attendance/days',['Attendance.Read']);
    const days = http.expectOne(r=>r.url==='/api/v1/attendance/days');
    expect(days.request.params.get('month')).toBe(istDate().slice(0,7)+'-01');
    days.flush({total:1,items:[{employeeCode:'EMP001',workDate:'2025-01-01T00:00:00',status:'Missing punch'}]});
    await fixture.whenStable();
    expect(page.textContent).toContain('Missing punch');
    expect(page.textContent).not.toContain('Biometric import');
  });

  it('submits a web punch without an employee or time override', async () => {
    const {page,fixture} = await open('/attendance/punch',['Attendance.Punch','Attendance.Read']);
    const punches = ()=>http.expectOne(r=>r.url==='/api/v1/attendance/punches');
    punches().flush({total:0,items:[]});
    await fixture.whenStable();
    Array.from(page.querySelectorAll('button')).find(b=>b.textContent?.trim()==='Check in')!.click();
    const post = http.expectOne('/api/v1/attendance/check-in');
    expect(post.request.body).toEqual({});
    post.flush(null);
    punches().flush({total:0,items:[]});
    await fixture.whenStable();
    expect(page.textContent).toContain('Checked in.');
  });

  it('loads the half-day form and refuses a cross-date half day', async () => {
    const {fixture,page} = await open('/leave/apply',['Leave.Apply','Leave.Read']);
    http.expectOne(r=>r.url==='/api/v1/leave/types').flush({total:1,items:[{id:7,name:'Sample',isActive:true}]});
    await fixture.whenStable();
    const selects = page.querySelectorAll<HTMLSelectElement>('main select');
    selects.forEach(s=>{s.selectedIndex=1;s.dispatchEvent(new Event('change'));});
    const set = (field:string,value:string) => {
      const el = page.querySelector<HTMLInputElement>('input[formcontrolname="'+field+'"]')!;
      el.value=value; el.dispatchEvent(new Event('input'));
    };
    set('fromDate','2025-01-31');set('toDate','2025-02-01');set('reason','Fixture');
    page.querySelector('main form')!.dispatchEvent(new Event('submit'));
    await fixture.whenStable();
    expect(page.textContent).toContain('Half days require');
    http.expectNone('/api/v1/leave/requests');
  });

  it('keeps edit actions off holiday readers',async()=>{
    const {page,fixture}=await open('/holidays',['Holiday.Read']);
    http.expectOne(r=>r.url==='/api/v1/holiday-calendars').flush({total:1,items:[{name:'Local calendar',locationName:'Pune'}]});
    await fixture.whenStable();
    expect(page.textContent).toContain('Local calendar');
    expect(page.textContent).not.toContain('Add calendar');
  });
});
