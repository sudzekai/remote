// Match the desktop gate: 20 ms RMS, a 240 ms hold and short attack/release ramps.
class VoiceGate extends AudioWorkletProcessor {
  constructor({ processorOptions }) {
    super()
    this.frame = new Float32Array(Math.round(sampleRate * 0.02))
    this.index = this.power = this.peak = this.hold = this.ramp = this.report = 0
    this.gain = 1
    this.settings = processorOptions
    this.port.onmessage = ({ data }) => {
      this.settings = data
    }
  }
  process(inputs, outputs) {
    const input = inputs[0]?.[0],
      output = outputs[0][0]
    const frame = this.frame
    for (let i = 0; i < output.length; i++) {
      const value = input?.[i] || 0
      this.power += value * value
      this.peak = Math.max(this.peak, Math.abs(value))
      // Delay by one frame so the limiter can use the peak of the entire frame.
      this.ramp = this.hold
        ? Math.min(1, this.ramp + 500 / sampleRate)
        : Math.max(0, this.ramp - 50 / sampleRate)
      output[i] = frame[this.index] * this.gain * this.ramp
      frame[this.index++] = value
      if (this.index === frame.length) {
        const { threshold, volume } = this.settings
        this.gain = Math.min(volume / 100, 0.9765625 / Math.max(this.peak, 1e-6))
        const rms = Math.sqrt(this.power / frame.length) * this.gain
        const db = 20 * Math.log10(Math.max(rms, 1e-6))
        if (threshold <= -70 || db >= threshold) this.hold = 12
        else if (this.hold) this.hold--
        if (++this.report === 3) {
          this.port.postMessage({ db, open: this.hold > 0, hot: (this.peak * volume) / 100 > 0.97 })
          this.report = 0
        }
        this.index = this.power = this.peak = 0
      }
    }
    return true
  }
}
registerProcessor('remote-gate', VoiceGate)
