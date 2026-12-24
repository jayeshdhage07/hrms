import { inject, NgModule } from '@angular/core';
import { Router, RouterModule } from '@angular/router';
import { AuthGuard } from '../../core/auth/guards';
import { AuthComponent } from './auth.component';
import { Auth0PanelComponent } from './auth0-panel.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'auth', children: [
      { path: 'login', component: AuthComponent },
      { path: 'forgot-password', component: AuthComponent },
      { path: 'reset-password', component: AuthComponent },
      { path: 'change-password', component: AuthComponent, canActivate: [AuthGuard] },
      { path: '', pathMatch: 'full', redirectTo: 'login' },
    ] },
    {
      path: '', pathMatch: 'full', component: Auth0PanelComponent,
      // Keep the callback URL intact for the SDK. The HRMS guard still owns ordinary visits.
      canActivate: [({queryParamMap: params}) =>
        params.has('state') && (params.has('code') || params.has('error'))
          ? true : inject(Router).parseUrl('/dashboard')],
    },
  ])],
  exports: [RouterModule],
})
export class AuthRoutingModule {}
