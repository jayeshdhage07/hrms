import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { FormBuilder, Validators } from '@angular/forms';
import { AuthService } from '../../core/auth/auth.service';
import { Listing, Operation } from '../../shared/listing';
import { DocumentService, FileInfo } from './document.service';

@Component({
  standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './document.component.html',
})
export class DocumentComponent {
  private readonly api = inject(DocumentService);
  private readonly auth = inject(AuthService);
  readonly id = Number(inject(ActivatedRoute).snapshot.paramMap.get('id') ?? this.auth.profile()?.employeeId);
  readonly list = new Listing<FileInfo>({CreatedAtUtc: 'Upload date', DocumentType: 'Document type'},
    q => this.api.list(this.id, q), true);
  readonly op = new Operation();
  readonly confirm = signal<number | null>(null);
  readonly form = inject(FormBuilder).nonNullable.group({
    documentType: ['', [Validators.required, Validators.maxLength(80), Validators.pattern(/.*\S.*/)]],
    isIdentity: false, releasedToEmployee: false, redactionConfirmed: [false, Validators.requiredTrue],
  });
  constructor() { if (this.id) this.list.load(); }

  upload(input: HTMLInputElement) {
    const file = input.files?.[0];
    if (this.form.invalid || !file || !file.size || file.size > 10 * 1024 * 1024 || !/\.(pdf|png|jpe?g)$/i.test(file.name)) {
      this.op.error.set('Enter a type, confirm redaction and select a PDF, PNG or JPEG up to 10 MB.');
      return;
    }
    const form = new FormData();
    form.append('file', file);
    for (const [key, value] of Object.entries(this.form.getRawValue())) form.append(key, String(value).trim());
    this.op.run(this.api.upload(this.id, form), () => {
      this.form.reset();
      input.value = '';
      this.op.notice.set('Document scanned and saved.');
      this.list.load();
    });
  }

  download(row: FileInfo) {
    this.op.run(this.api.download(row.employeeDocumentId), file => {
      const a = document.createElement('a');
      a.href = URL.createObjectURL(file);
      a.download = 'document-' + row.employeeDocumentId + '.' + file.type.split('/')[1];
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 30000);
    });
  }

  retire(row: FileInfo) {
    this.op.run(this.api.retire(row), () => {
      this.confirm.set(null);
      this.op.notice.set('Document retired.');
      this.list.load();
    });
  }
}
