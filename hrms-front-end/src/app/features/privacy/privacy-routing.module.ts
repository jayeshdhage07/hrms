import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { AuthGuard, PermissionGuard } from '../../core/auth/guards';
import { PrivacyComponent } from './privacy.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'notice', component: PrivacyComponent },
    { path: 'requests', component: PrivacyComponent, canActivate: [AuthGuard] },
    { path: 'queue', component: PrivacyComponent, canActivate: [PermissionGuard], data: {permission:'Privacy.Manage'} },
  ])],
  exports: [RouterModule],
})
export class PrivacyRoutingModule {}
