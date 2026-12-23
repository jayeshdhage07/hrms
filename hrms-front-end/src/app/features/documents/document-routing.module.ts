import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { DocumentComponent } from './document.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: 'employee/:id', component: DocumentComponent, canActivate: [PermissionGuard], data: { permission: 'Document.Read' } },
    { path: 'me', component: DocumentComponent, canActivate: [PermissionGuard], data: { permission: 'Document.Read' } },
  ])],
  exports: [RouterModule],
})
export class DocumentRoutingModule {}
