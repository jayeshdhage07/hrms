import { NgModule } from '@angular/core';
import { ReactiveFormsModule } from '@angular/forms';
import { SharedModule } from '../../shared/shared.module';
import { AccessRoutingModule } from './access-routing.module';
import { AccessService } from './access.service';
import { AccessComponent } from './access.component';

@NgModule({
  declarations: [AccessComponent],
  imports: [SharedModule, ReactiveFormsModule, AccessRoutingModule],
  providers: [AccessService],
})
export class AccessModule {}
