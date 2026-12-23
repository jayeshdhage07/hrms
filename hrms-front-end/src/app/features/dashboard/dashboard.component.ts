import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { catchError, exhaustMap, of, startWith, Subject } from 'rxjs';
import { HealthService, HealthStatus } from '../../core/health.service';

@Component({
  selector: 'app-dashboard',
  standalone: false,
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './dashboard.component.html',
  styleUrl: './dashboard.component.scss',
})
export class DashboardComponent {
  private readonly health = inject(HealthService);
  protected readonly refresh = new Subject<void>();
  protected readonly status = signal<HealthStatus | 'checking'>('checking');
  protected readonly checkedAt = signal<Date | null>(null);
  protected readonly today = new Date();

  constructor() {
    this.refresh
      .pipe(
        startWith(undefined),
        exhaustMap(() =>
          this.health.check().pipe(
            catchError(() => of('unavailable' as const)),
            startWith('checking' as const),
          ),
        ),
        takeUntilDestroyed(),
      )
      .subscribe((status) => {
        this.status.set(status);
        if (status !== 'checking') this.checkedAt.set(new Date());
      });
  }
}
