import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { AccessComponent } from './access.component';

@NgModule({
  imports: [RouterModule.forChild([
    ...['users', 'users/:id', 'roles', 'roles/:id'].map(path => ({
      path, component: AccessComponent, canActivate: [PermissionGuard],
      data: { permission: path.startsWith('users') ? 'User.Manage' : 'Role.Manage' },
    })),
  ])],
  exports: [RouterModule],
})
export class AccessRoutingModule {}
