import { NgModule } from '@angular/core';
import { SharedModule } from '../../shared/shared.module';
import { PayListModule } from '../payroll/pay-list.module';
import { TimeModule } from '../time/time.module';
import { ExitsComponent } from './exits.component';
import { ExitRoutingModule } from './exits-routing.module';

@NgModule({
  declarations: [ExitsComponent],
  imports: [SharedModule, PayListModule, TimeModule, ExitRoutingModule],
})
export class ExitModule {}
