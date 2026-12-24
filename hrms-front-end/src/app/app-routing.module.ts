import { NgModule } from '@angular/core';
import { RouterModule, Routes } from '@angular/router';
import { AuthGuard } from './core/auth/guards';
import { ForbiddenComponent } from './shared/forbidden.component';

const routes: Routes = [
  { path: 'privacy', loadChildren: () => import('./features/privacy/privacy.module').then(m => m.PrivacyModule) },
  { path: 'exits', loadChildren: () => import('./features/exits/exits.module').then(m => m.ExitModule) },
  { path: 'reports', loadChildren: () => import('./features/reports/reports.module').then(m => m.ReportModule) },
  { path: 'audit', loadChildren: () => import('./features/audit/audit.module').then(m => m.AuditModule) },
  { path: 'payroll', loadChildren: () => import('./features/payroll/payroll.module').then(m => m.PayrollModule) },
  { path: 'payslips', loadChildren: () => import('./features/payslips/payslips.module').then(m => m.PayslipsModule) },
  { path: 'attendance', loadChildren: () => import('./features/attendance/attendance.module').then(m => m.AttendanceModule) },
  { path: 'leave', loadChildren: () => import('./features/leave/leave.module').then(m => m.LeaveModule) },
  { path: 'holidays', loadChildren: () => import('./features/holidays/holidays.module').then(m => m.HolidayModule) },
  { path: 'access', loadChildren: () => import('./features/access/access.module').then(m => m.AccessModule) },
  { path: '403', component: ForbiddenComponent, canActivate: [AuthGuard] },
  { path: 'organisation', loadChildren: () => import('./features/organisation/organisation.module').then(m => m.OrganisationModule) },
  { path: 'employees', loadChildren: () => import('./features/employees/employee.module').then(m => m.EmployeeModule) },
  { path: 'documents', loadChildren: () => import('./features/documents/document.module').then(m => m.DocumentModule) },
  {
    path: 'dashboard',
    canActivate: [AuthGuard],
    loadChildren: () =>
      import('./features/dashboard/dashboard.module').then((m) => m.DashboardModule),
  },
  // The same lazy injector handles the registered root callback and /auth/*.
  { path: '', loadChildren: () => import('./features/auth/auth.module').then(m => m.AuthModule) },
  { path: '**', redirectTo: 'dashboard' },
];

@NgModule({
  imports: [RouterModule.forRoot(routes)],
  exports: [RouterModule],
})
export class AppRoutingModule {}
