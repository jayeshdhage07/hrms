import { NgModule } from '@angular/core';
import { SharedModule } from '../../shared/shared.module';
import { EmployeeRoutingModule } from './employee-routing.module';
import { DirectoryComponent } from './directory.component';
import { ProfileComponent } from './profile.component';
import { EmployeeFormComponent } from './employee-form.component';
import { PickerComponent } from './picker.component';
import { ProtectedComponent } from './protected.component';

@NgModule({
  declarations: [DirectoryComponent, ProfileComponent, EmployeeFormComponent, PickerComponent, ProtectedComponent],
  imports: [SharedModule, EmployeeRoutingModule],
})
export class EmployeeModule {}
