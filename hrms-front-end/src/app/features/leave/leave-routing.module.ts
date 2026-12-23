import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { TimePageComponent } from '../time/time-page.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'balances', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Read', page: 'leave/balances' } },
    { path: 'ledger', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Read', page: 'leave/ledger' } },
    { path: 'requests', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Read', page: 'leave/requests' } },
    { path: 'apply', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Apply', page: 'leave/apply' } },
    { path: 'approvals', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Approve', page: 'leave/approvals' } },
    { path: 'calendar', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Calendar', page: 'leave/calendar' } },
    { path: 'types', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Read', page: 'leave/types' } },
    { path: 'policies', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Leave.Manage', page: 'leave/policies' } },
  ])],
  exports: [RouterModule],
})
export class LeaveRoutingModule {}
