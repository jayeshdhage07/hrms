import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { DashboardComponent } from './dashboard.component';

@NgModule({
  imports: [
    RouterModule.forChild([{ path: '', component: DashboardComponent, title: 'Dashboard · HRMS' }]),
  ],
  exports: [RouterModule],
})
export class DashboardRoutingModule {}
