import { NgModule } from '@angular/core';
import { SharedModule } from '../../shared/shared.module';
import { PayListModule } from '../payroll/pay-list.module';
import { AuditComponent } from './audit.component';
import { AuditRoutingModule } from './audit-routing.module';

@NgModule({
  declarations: [AuditComponent],
  imports: [SharedModule, PayListModule, AuditRoutingModule],
})
export class AuditModule {}
