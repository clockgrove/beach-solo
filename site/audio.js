// A long, filtered noise bed shares the phase of the approaching sets.
export class ShoreAudio {
  async toggle() {
    if (!this.context) {
      const ctx = new AudioContext();
      this.context = ctx;
      const buffer = ctx.createBuffer(1, ctx.sampleRate * 8, ctx.sampleRate);
      const samples = buffer.getChannelData(0);
      for (let i = 0; i < samples.length; i++) samples[i] = Math.random() * 2 - 1;
      this.master = ctx.createGain();
      this.master.gain.value = 0;
      this.master.connect(ctx.destination);
      this.bands = [[125, .7], [1100, .6], [5400, 1.8]].map(([frequency, q], i) => {
        const source = ctx.createBufferSource();
        source.buffer = buffer; source.loop = true;
        const filter = ctx.createBiquadFilter();
        filter.type = 'bandpass'; filter.frequency.value = frequency; filter.Q.value = q;
        const gain = ctx.createGain();
        source.connect(filter).connect(gain).connect(this.master);
        source.start(0, i * 1.7);
        return gain;
      });
    }
    await this.context.resume();
    this.enabled = !this.enabled;
    this.master.gain.setTargetAtTime(this.enabled ? .48 : 0, this.context.currentTime, .15);
    return this.enabled;
  }
  update(t, wind, x, phaseOffset) {
    if (!this.enabled) return;
    const now = this.context.currentTime;
    const coast = .68*Math.sin(x*.13) + 1.2*Math.sin(x*.048) + .28*Math.sin(x*.60);
    const arrival = t - 1.5;
    const phase = coast*.36 + x*.115 + arrival*(.82+.21*wind) + phaseOffset
      + .24*Math.sin(.27*x+.085*coast+arrival*.085) + .085*Math.sin(.71*x-.11*coast);
    const wash = .5 + .5 * Math.cos(phase);
    const boom = Math.max(0, Math.cos(phase + 1.1)) ** 5;
    const rattle = (1 - wash) ** 3 * (.6 + .4 * Math.sin(37 * t) * Math.cos(13 * t));
    [.16 + boom * (1.7 + wind), .035 + .39 * wash, .014 + .14 * rattle].forEach((level, i) =>
      this.bands[i].gain.setTargetAtTime(level, now, .09));
  }
}
