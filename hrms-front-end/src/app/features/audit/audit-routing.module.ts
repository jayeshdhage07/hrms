import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { AuditComponent } from './audit.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'events', component: AuditComponent, canActivate: [PermissionGuard], data: { permission: 'Audit.Read', page: 'events' } },
    { path: 'events/:id', component: AuditComponent, canActivate: [PermissionGuard], data: { permission: 'Audit.Read', page: 'events/:id' } },
  ])],
  exports: [RouterModule],
})
export class AuditRoutingModule {}
