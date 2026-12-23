import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { DirectoryComponent } from './directory.component';
import { ProfileComponent } from './profile.component';
import { EmployeeFormComponent } from './employee-form.component';
import { ProtectedComponent } from './protected.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: '', component: DirectoryComponent, canActivate: [PermissionGuard], data: { permission: 'Directory' } },
    { path: 'me', component: ProfileComponent, canActivate: [PermissionGuard], data: { permission: 'Directory' } },
    { path: 'new', component: EmployeeFormComponent, canActivate: [PermissionGuard], data: { permission: 'Employee.Create' } },
    { path: ':id/edit', component: EmployeeFormComponent, canActivate: [PermissionGuard], data: { permission: 'Employee.Write' } },
    { path: ':id/history', component: EmployeeFormComponent, canActivate: [PermissionGuard], data: { permission: 'History.Read', history: true } },
    { path: ':id/identity', component: ProtectedComponent, canActivate: [PermissionGuard], data: { permission: 'Identity.Read', section: 'identity' } },
    { path: ':id/bank', component: ProtectedComponent, canActivate: [PermissionGuard], data: { permission: 'Identity.Read', section: 'bank' } },
    { path: ':id/statutory', component: ProtectedComponent, canActivate: [PermissionGuard], data: { permission: 'Identity.Read', section: 'statutory' } },
    { path: ':id', component: ProfileComponent, canActivate: [PermissionGuard], data: { permission: 'Directory' } },
  ])],
  exports: [RouterModule],
})
export class EmployeeRoutingModule {}
