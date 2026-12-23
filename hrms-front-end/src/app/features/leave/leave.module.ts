import { NgModule } from '@angular/core';
import { TimeModule } from '../time/time.module';
import { LeaveRoutingModule } from './leave-routing.module';

@NgModule({ imports: [TimeModule, LeaveRoutingModule] })
export class LeaveModule {}
