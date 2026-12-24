import { ChangeDetectionStrategy, Component, DestroyRef, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormBuilder } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { finalize, Observable, of, switchMap, tap } from 'rxjs';
import { AuthService } from '../../core/auth/auth.service';
import { Notice, PrivacyCase, PrivacyService } from './privacy.service';

@Component({
  standalone: false,
  selector: 'app-privacy',
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './privacy.component.html',
  styles: [`
    :host {display:block; max-width:55rem; padding:1rem; margin:auto; overflow-wrap:anywhere}
    form, article, footer {display:flex; flex-wrap:wrap; gap:.8rem; align-items:center; padding:1rem 0; border-top:1px solid #ccd4df}
    label {display:grid; gap:.4rem} select,input,button {padding:.65rem; font:inherit}
    article div {flex:1 1 18rem} p {line-height:1.6; white-space:pre-line}
  `],
})
export class PrivacyComponent {
  private readonly api = inject(PrivacyService);
  private readonly destroy = inject(DestroyRef);
  private readonly path = inject(ActivatedRoute).snapshot.routeConfig?.path;
  readonly queue = this.path === 'queue';
  readonly publicNotice = this.path === 'notice';
  readonly auth = inject(AuthService);
  readonly notice = signal<Notice | null>(null);
  readonly rows = signal<PrivacyCase[]>([]);
  readonly busy = signal(false);
  readonly error = signal(false);
  readonly page = signal(1);
  readonly total = signal(0);
  readonly form = inject(FormBuilder).nonNullable.group({
    kind: this.queue ? 'Incident' : 'Access', group: 'Documents', date: '',
  });

  constructor() { this.reload(); }

  reload(page = 1, change: Observable<unknown> = of(null)) {
    if (this.busy()) return;
    this.busy.set(true);
    this.error.set(false);
    change.pipe(
      switchMap(() => this.api.notice()),
      tap(n => this.notice.set(n)),
      switchMap(() => this.publicNotice ? of(null) : this.api.list(this.queue, page)),
      takeUntilDestroyed(this.destroy),
      finalize(() => this.busy.set(false)),
    ).subscribe({
      next: result => {
        this.rows.set(result?.items ?? []);
        this.page.set(page);
        this.total.set(result?.total ?? 0);
      },
      error: () => this.error.set(true),
    });
  }

  submit() {
    const {kind, group, date} = this.form.getRawValue();
    const retention = kind === 'Retention';
    if (retention && !date) return;
    this.reload(1, this.api.open(this.queue, kind, retention ? group : null, retention ? date : null, this.notice()?.version));
  }

  decide(row: PrivacyCase, stage: string) {
    this.reload(this.page(), this.api.decide(row, stage));
  }
}
