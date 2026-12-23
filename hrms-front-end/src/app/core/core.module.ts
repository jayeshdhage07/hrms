import { provideHttpClient } from '@angular/common/http';
import { NgModule } from '@angular/core';
import { HealthService } from './health.service';

@NgModule({
  providers: [provideHttpClient(), HealthService],
})
export class CoreModule {}
