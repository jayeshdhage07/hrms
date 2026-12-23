import { CommonModule } from '@angular/common';
import { NgModule } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatToolbarModule } from '@angular/material/toolbar';
import { HasPermissionDirective } from './has-permission.directive';
import { ForbiddenComponent } from './forbidden.component';
import { RouterModule } from '@angular/router';
import { ReactiveFormsModule } from '@angular/forms';
import { ListToolsComponent, StatusComponent } from './list-tools.component';

@NgModule({
  declarations: [HasPermissionDirective, ForbiddenComponent, ListToolsComponent, StatusComponent],
  imports: [MatButtonModule, RouterModule, ReactiveFormsModule],
  exports: [CommonModule, MatButtonModule, MatToolbarModule, HasPermissionDirective,
    ReactiveFormsModule, ListToolsComponent, StatusComponent],
})
export class SharedModule {}
