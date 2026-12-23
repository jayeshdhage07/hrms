import { HttpErrorResponse } from '@angular/common/http';
import { DestroyRef, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { Observable, Subscription, finalize } from 'rxjs';

export interface Page<T> { total: number; items: T[] }
export interface Saved { id: number; rowVer: string }
export type Query = Record<string, string | number | boolean>;
export type Order = Record<string, string>;

export function errorMessage(e: HttpErrorResponse) {
  if (e.status === 409 && typeof e.error?.detail === 'string') return e.error.detail;
  switch (e.status) {
    case 400: return 'Check the entered values and required fields.';
    case 403: return 'You do not have access to this record.';
    case 404: return 'This record is unavailable.';
    case 409: return 'Change could not be saved. Reload and check for duplicate codes, inactive assignments, reporting cycles or overlapping dates.';
    case 413: return 'Select a file between 1 byte and 10 MB.';
    case 415: return 'File format does not match the selected type.';
    case 422: return 'File blocked. Check that it is safe and fully redacted.';
    case 503: return 'A required service is unavailable. Check encryption and scanning configuration.';
    default: return 'Request failed. Please try again.';
  }
}

export class Operation {
  private readonly destroy = inject(DestroyRef);
  private active?: Subscription;
  readonly busy = signal(false);
  readonly error = signal('');
  readonly notice = signal('');

  run<T>(request: Observable<T>, success: (data: T) => void, replace = false) {
    if (this.busy() && !replace) return;
    this.active?.unsubscribe();
    this.error.set('');
    this.notice.set('');
    this.busy.set(true);
    this.active = request.pipe(takeUntilDestroyed(this.destroy), finalize(() => this.busy.set(false))).subscribe({
      next: success,
      error: (error: HttpErrorResponse) => this.error.set(errorMessage(error)),
    });
  }
}

export class Listing<T> {
  readonly op = new Operation();
  readonly rows = signal<T[]>([]);
  readonly page = signal(1);
  readonly total = signal(0);
  readonly size = 20;
  search = '';
  sort: string;
  descending: boolean;
  constructor(readonly orders: Order, private readonly fetch: (q: Query) => Observable<Page<T>>, desc = false) {
    this.sort = Object.keys(orders)[0];
    this.descending = desc;
  }

  load(page = 1) {
    this.rows.set([]);
    this.page.set(page);
    this.op.run(this.fetch({ pageNumber: page, pageSize: this.size, search: this.search.trim(),
      sort: this.sort, descending: this.descending }), result => {
      this.rows.set(result.items);
      this.total.set(result.total);
    }, true);
  }
}
