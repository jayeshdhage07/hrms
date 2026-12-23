import { NgModule } from '@angular/core';
import { TimeModule } from '../time/time.module';
import { AttendanceRoutingModule } from './attendance-routing.module';

@NgModule({ imports: [TimeModule, AttendanceRoutingModule] })
export class AttendanceModule {}
