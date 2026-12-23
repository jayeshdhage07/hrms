import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { TimePageComponent } from '../time/time-page.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'days', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Attendance.Read', page: 'attendance/days' } },
    { path: 'punch', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Attendance.Punch', page: 'attendance/punch' } },
    { path: 'regularisations', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Attendance.Read', page: 'attendance/regularisations' } },
    { path: 'approvals', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Attendance.Approve', page: 'attendance/approvals' } },
    { path: 'imports', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Attendance.Manage', page: 'attendance/imports' } },
    { path: 'locks', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Attendance.Manage', page: 'attendance/locks' } },
  ])],
  exports: [RouterModule],
})
export class AttendanceRoutingModule {}
