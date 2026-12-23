import { provideHttpClient, withInterceptors } from '@angular/common/http';
import { AuthService } from './auth/auth.service';
import { authInterceptor } from './auth/auth.interceptor';
import { NgModule } from '@angular/core';
import { HealthService } from './health.service';

@NgModule({
  providers: [provideHttpClient(withInterceptors([authInterceptor])), HealthService, AuthService],
})
export class CoreModule {}
