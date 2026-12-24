import { NgModule } from '@angular/core';
import { SharedModule } from '../../shared/shared.module';
import { PayListModule } from '../payroll/pay-list.module';
import { ReportsComponent } from './reports.component';
import { ReportRoutingModule } from './reports-routing.module';

@NgModule({
  declarations: [ReportsComponent],
  imports: [SharedModule, PayListModule, ReportRoutingModule],
})
export class ReportModule {}
