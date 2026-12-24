import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { catchError, exhaustMap, of, startWith, Subject } from 'rxjs';
import { HealthService, HealthStatus } from '../../core/health.service';
import { AuthService } from '../../core/auth/auth.service';
import { Operation } from '../../shared/listing';
import { DashboardService, Metric } from './dashboard.service';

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
  private readonly auth = inject(AuthService);
  private readonly api = inject(DashboardService);
  readonly metrics = signal<Metric[]>([]);
  readonly op = new Operation();
  readonly groups = ['Workforce','Attendance','Leave'];
  group(key:string) { return this.metrics().filter(m=>m.series===key); }
  maximum(key:string) { return Math.max(1,...this.group(key).map(m=>m.value??0)); }
  load() {
    if (this.auth.profile()?.grants.length) this.op.run(this.api.cards(),data=>this.metrics.set(data));
  }

  constructor() {
    this.load();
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
