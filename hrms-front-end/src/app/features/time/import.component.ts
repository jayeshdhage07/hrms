import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormBuilder, Validators } from '@angular/forms';
import { from, map, switchMap } from 'rxjs';
import { Operation } from '../../shared/listing';
import { ImportResult, TimeService } from './time.service';

@Component({
  standalone: false, selector: 'hr-import', changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <section class="panel workspace">
      <h2>Upload punches</h2>
      <p>UTF-8 CSV · maximum 100 rows per batch · IST · IN or OUT</p>
      <a href="punch-template.csv" download>Download example CSV</a>
      <form [formGroup]="mapping" (ngSubmit)="preview()" (input)="reset()">
        <label>CSV file<input type="file" accept=".csv,text/csv" (change)="choose($event)"></label>
        <div class="fields">
          <label>Employee code column<input formControlName="employeeColumn"></label>
          <label>Time column<input formControlName="timeColumn"></label>
          <label>Direction column<input formControlName="directionColumn"></label>
          <label>Device column<input formControlName="deviceColumn"></label>
        </div>
        <small>Use yyyy-MM-dd HH:mm:ss for device timestamps. Example rows are fictional.</small>
        <div><button matButton="outlined" [disabled]="!file() || mapping.invalid || op.busy()">Preview</button></div>
      </form>
      <hr-status [operation]="op"/>
      @if (result(); as data) {
        @if (data.committed) { <p role="status">Import complete. Duplicates were skipped.</p> }
        @else if (ready()) {
          <button matButton="filled" [disabled]="op.busy()" (click)="commit()">Import punches</button>
          <p>Review mixed sources under Attendance after importing.</p>
        } @else { <p role="alert">No changes made. Correct the flagged rows and preview again.</p> }
        <table><thead><tr><th>CSV line</th><th>Result</th></tr></thead><tbody>
          @for (line of data.lines; track $index) { <tr><td>{{line.lineNumber}}</td><td>{{line.outcome}}</td></tr> }
        </tbody></table>
      }
    </section>`,
  styles: ['form {margin-top:1rem}'],
})
export class ImportComponent {
  private readonly api = inject(TimeService);
  readonly mapping = inject(FormBuilder).nonNullable.group({
    employeeColumn:['EmployeeCode',Validators.required], timeColumn:['PunchDateTime',Validators.required],
    directionColumn:['PunchType',Validators.required], deviceColumn:['DeviceId',Validators.required],
  });
  readonly op = new Operation();
  readonly file = signal<File | null>(null);
  readonly result = signal<ImportResult | null>(null);
  private csv = '';
  private generation = 0;

  reset() { this.generation++; this.csv = ''; this.result.set(null); }
  choose(event: Event) {
    this.reset();
    const selected = (event.target as HTMLInputElement).files?.[0];
    this.file.set(null);
    if (!selected || !selected.size || selected.size > 200000 || !/\.csv$/i.test(selected.name)) {
      this.op.error.set('Choose a CSV file up to 200 KB.');
      return;
    }
    this.op.error.set('');
    this.file.set(selected);
  }
  preview() {
    const file = this.file();
    if (!file || this.mapping.invalid) return;
    this.reset();
    const version = this.generation;
    const columns = this.mapping.getRawValue();
    this.op.run(from(file.text()).pipe(switchMap(csv=>this.api.importFile(csv,columns,false).pipe(
      map(result => ({ csv, result }))))), data=>{
      if (version === this.generation) { this.csv = data.csv; this.result.set(data.result); }
    });
  }
  ready() { return this.result()?.lines.every(x=>['Ready','Duplicate','Review sources'].includes(x.outcome)); }
  commit() {
    if (!this.csv || !this.ready() || this.result()?.committed) return;
    const version = this.generation;
    this.op.run(this.api.importFile(this.csv,this.mapping.getRawValue(),true), data=>{
      if (version === this.generation) this.result.set(data);
    });
  }
}
