import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { AuthGuard } from '../../core/auth/guards';
import { AuthComponent } from './auth.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'login', component: AuthComponent },
    { path: 'forgot-password', component: AuthComponent },
    { path: 'reset-password', component: AuthComponent },
    { path: 'change-password', component: AuthComponent, canActivate: [AuthGuard] },
    { path: '', pathMatch: 'full', redirectTo: 'login' },
  ])],
  exports: [RouterModule],
})
export class AuthRoutingModule {}
