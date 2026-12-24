import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { ReportsComponent } from './reports.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'headcount', component: ReportsComponent, canActivate: [PermissionGuard], data: { permission: 'Report.Workforce', page: 'headcount' } },
    { path: 'attrition', component: ReportsComponent, canActivate: [PermissionGuard], data: { permission: 'Report.Workforce', page: 'attrition' } },
    { path: 'attendance', component: ReportsComponent, canActivate: [PermissionGuard], data: { permission: 'Report.Time', page: 'attendance' } },
    { path: 'payroll', component: ReportsComponent, canActivate: [PermissionGuard], data: { permission: 'Report.Payroll', page: 'payroll' } },
  ])],
  exports: [RouterModule],
})
export class ReportRoutingModule {}
