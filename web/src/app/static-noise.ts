import { ChangeDetectionStrategy, Component, DestroyRef, ElementRef, effect, inject, input, viewChild } from '@angular/core';

const WIDTH = 240;
const HEIGHT = 135;

@Component({
  selector: 'app-static-noise',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `<canvas #canvas class="absolute inset-0 size-full [image-rendering:pixelated]" [style.opacity]="amount()"></canvas>`,
})
export class StaticNoise {
  readonly amount = input.required<number>();

  private readonly canvas = viewChild.required<ElementRef<HTMLCanvasElement>>('canvas');
  private frame = 0;
  private drawnAt = 0;

  constructor() {
    effect(() => {
      const visible = this.amount() > 0.01;
      if (visible && !this.frame) this.frame = requestAnimationFrame(this.draw);
      if (!visible) this.stop();
    });
    inject(DestroyRef).onDestroy(() => this.stop());
  }

  private stop(): void {
    cancelAnimationFrame(this.frame);
    this.frame = 0;
  }

  private readonly draw = (now: number): void => {
    this.frame = requestAnimationFrame(this.draw);
    if (now - this.drawnAt < 40) return;
    this.drawnAt = now;

    const canvas = this.canvas().nativeElement;
    if (canvas.width !== WIDTH) {
      canvas.width = WIDTH;
      canvas.height = HEIGHT;
    }
    const context = canvas.getContext('2d');
    if (!context) return;

    const image = context.createImageData(WIDTH, HEIGHT);
    const pixels = new Uint32Array(image.data.buffer);
    const band = Math.random() * HEIGHT;
    for (let y = 0; y < HEIGHT; y++) {
      const torn = Math.abs(y - band) < 6;
      for (let x = 0; x < WIDTH; x++) {
        const v = (Math.random() * (torn ? 255 : 190)) | 0;
        const alpha = torn ? 255 : (Math.random() * 255) | 0;
        pixels[y * WIDTH + x] = (alpha << 24) | (v << 16) | (v << 8) | v;
      }
    }
    context.putImageData(image, 0, 0);
  };
}
