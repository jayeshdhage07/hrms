import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { OrganisationComponent } from './organisation.component';
import { TimePageComponent } from '../time/time-page.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'shifts', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Org.Read', page: 'organisation/shifts' } },
    { path: 'assignments', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Org.Manage', page: 'organisation/assignments' } },
    { path: 'locations', component: OrganisationComponent, canActivate: [PermissionGuard], data: { permission: 'Org.Read', kind: 'locations' } },
    { path: 'departments', component: OrganisationComponent, canActivate: [PermissionGuard], data: { permission: 'Org.Read', kind: 'departments' } },
    { path: 'designations', component: OrganisationComponent, canActivate: [PermissionGuard], data: { permission: 'Org.Read', kind: 'designations' } },
  ])],
  exports: [RouterModule],
})
export class OrganisationRoutingModule {}
