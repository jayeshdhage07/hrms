import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { map, Observable } from 'rxjs';
import { environment } from '../../environments/environment';

export type HealthStatus = 'healthy' | 'empty' | 'unavailable';

@Injectable()
export class HealthService {
  private readonly http = inject(HttpClient);

  check(): Observable<HealthStatus> {
    return this.http
      .get(`${environment.apiBaseUrl}/health`, { responseType: 'text', timeout: 5000 })
      .pipe(
        map((body) => {
          if (!body?.trim()) return 'empty';
          return body.trim() === 'Healthy' ? 'healthy' : 'unavailable';
        }),
      );
  }
}
