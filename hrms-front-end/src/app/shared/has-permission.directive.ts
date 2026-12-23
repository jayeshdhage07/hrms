import { Directive, effect, inject, input, TemplateRef, ViewContainerRef } from '@angular/core';
import { AuthService } from '../core/auth/auth.service';

@Directive({ selector: '[hasPermission]', standalone: false })
export class HasPermissionDirective {
  readonly hasPermission = input.required<string>();
  private readonly auth = inject(AuthService);
  private readonly template = inject(TemplateRef<unknown>);
  private readonly view = inject(ViewContainerRef);

  constructor() {
    effect(() => {
      if (this.auth.has(this.hasPermission())) {
        if (!this.view.length) this.view.createEmbeddedView(this.template);
      } else {
        this.view.clear();
      }
    });
  }
}
