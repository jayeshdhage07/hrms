import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { ExitsComponent } from './exits.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: '', component: ExitsComponent, canActivate: [PermissionGuard], data: { permission: 'Exit.Read', page: '' } },
    { path: 'request', component: ExitsComponent, canActivate: [PermissionGuard], data: { permission: 'Exit.Request', page: 'request' } },
    { path: 'policies', component: ExitsComponent, canActivate: [PermissionGuard], data: { permission: 'Exit.Manage', page: 'policies' } },
    { path: ':id', component: ExitsComponent, canActivate: [PermissionGuard], data: { permission: 'Exit.Read', page: ':id' } },
  ])],
  exports: [RouterModule],
})
export class ExitRoutingModule {}
