import { NgModule } from '@angular/core';
import { ReactiveFormsModule } from '@angular/forms';
import { AuthClientConfig, AuthModule as Auth0Module, AuthState } from '@auth0/auth0-angular';
import { environment } from '../../../environments/environment';
import { SharedModule } from '../../shared/shared.module';
import { AuthRoutingModule } from './auth-routing.module';
import { AuthComponent } from './auth.component';
import { Auth0PanelComponent } from './auth0-panel.component';

@NgModule({
  declarations: [AuthComponent, Auth0PanelComponent],
  imports: [
    SharedModule, ReactiveFormsModule, AuthRoutingModule,
    Auth0Module.forRoot({
      ...environment.auth0,
      authorizationParams: { redirect_uri: window.location.origin },
      cacheLocation: 'memory',
      errorPath: '/auth/login',
    }),
  ],
  // Scope the SDK's root-default dependencies to its single lazy client.
  providers: [AuthClientConfig, AuthState],
})
export class AuthModule {}
