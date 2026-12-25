// Engine_Ncoco.sc v3.10
// v3.10: bump de version de la rama fix/stability-and-storage (ver CHANGELOG v3.10 en ncoco.lua).
// v3.07 SE ELIMINA EL MODO SAMPLE & HOLD (decision del autor):
// 1. La salida retentiva cN de los 6 petalos es SIEMPRE Track & Hold. Se van el
//    parametro global "Petal S&H/T&H" (ver param_set.lua) y, aqui, el arg pGate
//    del SynthDef, el addCommand p_gate, el Latch, el Select de eleccion y los
//    seis relojes t1..t6, que solo existian para el Latch.
// 2. El T&H se aplica ahora en forma DIRECTA (un Gate con la fase del propio
//    petal, mas un Lag de 4 ms), en vez de un Select que elegia entre Latch y
//    Gate. El reloj sigue siendo la fase del propio petal, o sea servicio 50/50
//    exacto, y el sonido con Shape=Castle es el de la rama T&H de v3.04.
// 3. AHORRO: -18 ugens (6 Select + 6 Latch + 6 Trig1) y -6 vars (t1..t6).
// 4. MIGRACION: no hace falta. Si un PSET guardado tiene petal_gate_mode en 2
//    (T&H) sigue igual; en 1 (S&H) el parametro ya no existe y norns lo ignora.
//    El default del motor ahora ES T&H, que es justo lo que se queria.
// v3.06 SHAPE POR FIN MODULA. Regresion desde 7737aaa (v2.52):
// 1. QUE PASABA: la matriz leia SIEMPRE la rama cruda del petal (la que escribe
//    LocalOut), asi que Shape (Tri | Castle) solo afectaba al OSC /update. Con
//    Castle el display dibujaba escalones y el sonido seguia siendo el
//    triangulo: el parametro llevaba anos siendo decorativo.
// 2. LA PRUEBA ESTA EN DOS LINEAS DEL MISMO FICHERO: LocalOut escribe [p1..p6]
//    y SendReply envia [out1..out6]. yellowL/yellowR SI aparecen igual en las
//    dos, o sea que la intencion era la misma; los petalos se separaron solos.
//    Y el historial lo confirma: en NINGUN commit LocalOut llevo la version con
//    shape (la busqueda de esa forma sale vacia en todo el repo). La cadena se
//    rompio en 2.52 y no se nota al releer el codigo.
// 3. POR QUE NADIE LO NOTO: con Shape=Tri (el default) outN == pN, y las dos
//    ramas coinciden. El bug solo aparece cuando usas la funcion, que es justo
//    cuando el display te hacia fiar.
// 4. SE RESTAURA EL DISENO ORIGINAL (b13f4da), que tenia DOS etapas de
//    sources_sig: la cruda para la frecuencia de los petalos y la de outN para
//    los destinos de audio. Shape es un filtro de SALIDA, no parte del
//    oscilador: el anillo genera, y outN decide que se manda hacia fuera.
// 5. LA ETAPA A NO SE TOCA, y no por capricho: mod_pN se resuelve con ella y
//    alimenta la fase del propio petal. Si leyera outN (valor del bloque
//    actual) habria un lazo algebraico petal -> sources_sig -> mod_pN -> petal
//    sin retardo, y SuperCollider no puede construir eso. El retardo de un
//    bloque de fb_petals es lo que rompe el lazo. El acoplamiento del anillo
//    (fb_petals[5] en p1) sigue crudo por el mismo motivo.
// 6. POR QUE .tanh: es el MISMO acondicionamiento que ya tenia la rama cruda
//    (fb_petals = feedback_in[0..5].tanh). Mantenerlo deja el pico en 0.76 y el
//    caracter intacto; quitarlo haria que la modulacion llegase un 24% mas
//    fuerte. Con Tri (el default) lo unico que cambia es el retardo de un
//    bloque (~1.3 ms): inaudible. Quien no usa Shape no oye nada distinto.
// 7. COSTE: +8 ugens (6 tanh + 2 K2A duplicados), 0 vars, 0 canales
//    LocalIn/LocalOut y 0 paquetes OSC. Se REUTILIZA sources_sig, que a partir
//    de la etapa B ya no hace falta en su version cruda.
// 8. TEST: tools/verify_p29_petals.lua fija el ORDEN (out6 -> etapa B ->
//    mod_val_speedL, y las 6 mod_pN antes de la etapa B) y comprueba que
//    display y matriz leen la misma variable.
// v3.05 POLARIDAD BIPOLAR CENTRADA (mismo numero de vars y de ugens):
// 1. FIX: el re-centrado bipolar era pN-0.5, que deja el rango en +-0.5 cuando
//    Abs llega a 1.0. Como la matriz aplica .tanh (fb_petals), en Abs el pico
//    era tanh(1)=0.76 y en bipolar se quedaba en tanh(0.5)=0.46, el 61% del
//    recorrido: el bipolar "se oia flojo" frente a Abs en vez de recorrer lo
//    mismo en las dos direcciones.
// 2. Ahora es 2*pN-1. El CERO cae en el centro exacto de la rampa rectificada
//    (p=0.5 -> 0) y el pico vuelve a tanh(1)=0.76, identico al de Abs.
// 3. SIGUE SIENDO +0 VARS: solo cambia la expresion de la rama 1 del Select.
//    Con pBipolar=0 (default) la senal es bit-identica a v3.03/v3.04, porque
//    la rama 0 no se ha tocado.
// 4. TEST: tools/verify_p29_petals.lua fija los numeros exactos (tanh(1) en
//    los dos modos, cero en el centro) y exige que la forma vieja pN-0.5 no
//    quede en ninguna de las 6 ramas.
// v3.04 PETAL SHAPE - dos modos opt-in, comportamiento por defecto IDENTICO:
// 1. pBipolar (0=Abs, por defecto | 1=Bipolar). Tras la rampa rectificada (.abs)
//    se re-centra a [-0.5,+0.5] con Select.kr, de modo que el acoplamiento del
//    anillo pasa a con signo y el "cero" deja de ser un pulso para ser una
//    envolvente 50/50. Se REUTILIZA p1..p6 -> 0 vars nuevos. Con pBipolar=0 la
//    senal es bit-identica a v3.03.
// 2. pGate (0=S&H, por defecto | 1=Track & Hold). En T&H cada cN sigue pN durante
//    la primera mitad del ciclo de b_phN (reloj 50/50 exacto) y congela el ultimo
//    valor en la segunda. El par (valor, reloj) es el MISMO que ya usaba el Latch:
//    c1 toma p6 con el reloj de b_ph1. Se REUTILIZA c1..c6 -> 0 vars nuevos.
//    Con pGate=0 la senal es bit-identica a v3.03.
//    [v3.07] HISTORICO: pGate ya NO EXISTE. Se elimino el modo S&H y la salida
//    retentiva es siempre T&H, o sea que ahora se comporta como pGate=1 de este
//    parrafo. Los numeros de este bloque (6 Select + 6 Gate + 6 Lag) tambien son
//    historicos: el coste real actual esta en el bloque v3.07 de la cabecera.
// 3. Select NO cortocircuita: ambas ramas se evaluan siempre. +24 ugen
//    (6 Select de polaridad + 6 Select + 6 Gate + 6 Lag de T&H), todos de una
//    sola muestra. No se tocan LocalIn/LocalOut (10/10, cuadrados) ni el OSC
//    /update de 30 Hz, asi que el presupuesto de OSC no cambia.
// v3.01: SOLO se actualizó la etiqueta de versión (unificación del proyecto).
//   El CÓDIGO del motor NO se tocó en v3.01.
// v3.00 FASE 2 - BIT MODES: single per-mode selector (see BIT_MODES_FINDINGS.md).
// 1. REPLACE bitDepthL/R (8/12/14) + is8/is12/isAdpcm flags with modeL/R (0-3).
//    The old index arithmetic (is8 + is12*2 + isAdpcm*3) could NEVER reach the
//    mu-law branch, so the menu "8bit" slot actually played mu-law. A single mode
//    number used directly as a Select index makes that bug class impossible.
//    (A correct modeL/R design existed in commit 7d05543.)
// 2. MODES: 0=8bit  1=12bit  2=SBC  3=mu-law. Menu order 1/2/3 unchanged so
//    existing PSETs keep their meaning; mu-law appended as the 4th option.
// 3. 8-bit RESTORED from the original 8/12/16 implementation (2f85646, 2026-05-27):
//    SR 16000, filter 7000, noise 0.008, bleed 0.0025, jitter 0.02, round(0.5**8).
//    All six parameters were already untouched; only the quantizer had been
//    swapped for mu-law. 12bit and SBC are bit-for-bit identical to before.
// 4. mu-law (NEW): SR 22000, filter 11111, noise 0.006, bleed 0.0011, jitter 0.011.
// CLEANUP v3.00 FASE 1 (no audio change):
// 1. REMOVED dead SynthDef arg `interp=2` (never referenced; the interpolation
//    value is computed inline from the mode flags).
// 2. REMOVED dead arg `slew_speed` + its addCommand (never used in the DSP
//    body; slew_amp and slew_misc ARE used and were kept).
// CHANGELOG v2.20:
// 1. REPLACE: NICAM → SBC (Sub-Band Coding) 2-bandas. Crossover LPF+HPF 6.8kHz (suma plana).
//    Banda baja 10-bit + TPDF dither, banda alta 5-bit + TPDF dither. 48kHz nativo.
//    Feedforward puro, sin bloques, sin feedback, sin LocalIn/Out extra.
// 2. FIX: Feedback LPF subido 14kHz → 16kHz (SBC confina ruido a banda alta).
// 3. REMOVE: nicamBitsL/R params + commands (SBC es hardcoded 10+5).
// CHANGELOG v2.14:
// 1. FIX: NICAM — 2× BLowPass4 anti-aliasing @ 12600/13000 + 2× BLowPass4 reconstrucción @ 12600/13000.
//    - TPDF dither antes de Latch decorrelaciona ruido de cuantización.
//    - De-énfasis corregido: BHiShelf -18.25dB (corta agudos, no graves).
// CHANGELOG v2.13:
// 1. REWRITE: NICAM (Block Floating Point + J.17 companding) replaces CVSD.
//    - Sample rate 32kHz (isAdpcmL/R mode), BFP 2-16 bit mantissa (default 10).
//    - 3× BLowPass4 cascadeadas por canal para anti-aliasing (12800/13200 Hz L/R).
//    - Pre-énfasis J.17 (BHiShelf, 1383/1425 Hz L/R) antes de cuantización.
//    - Filtro feedback ajustado a 14kHz.
//    - 10 vars total (mismo presupuesto que CVSD).
// 2. HARDCODE: DFM1 gain fijado a 0.32 inline (eliminado arg + addCommand + param).
// CHANGELOG v2.11:
// CHANGELOG v2.09:
// 1. NEW: ADPCM 6-bit G.726 mode replaces 16-bit (bitDepthL/R==14).
//    - 22kHz sample rate, filter 10000, jitter 0.01, bleed 0.003, noise 0.002
//    - Real G.726 adaptive prediction with step table (ROM) via LocalIn/Out state.
//    - 0 new vars: LocalIn 10→14, LocalOut +4 channels (stepL, predL, stepR, predR).
// CHANGELOG v2.08:
// 1. FIX: Inlined ~24 vars to stay under SynthDef var limit (fixes rec/feedback bug on ch1).
// 2. KEPT: μ-law companding from v2.07.
// CHANGELOG v2.07:
// 1. NEW: μ-law 8-bit companding replaces 12-bit linear quantization (bitDepthL/R==12).
//    Encode → quantize 256 levels → decode, with inherent noise shaping via log curve.
// 2. TWEAK: Dither for μ-law mode increased from 0.0016 to 0.004.
// CHANGELOG v2.06:
// 1. FIX: DFM1 LPF now 2-stage cascade with pre-attenuation (0.7) to tame nonlinearity.
// 2. FIX: HPF is ALWAYS Classic (HPF.ar) in both modes - 15kHz max, closes properly.
// 3. TWEAK: Default DFM1 gain 0.15 (conservative for 2-stage LPF cascade).
// CHANGELOG v2.04:
// 1. ENHANCEMENT: DJ Filter now has DFM1 option (menu param, default=Classic).
// 2. FIX: Removed dead ampL/ampR commands (overwritten by "both" commands below).
// CHANGELOG v2.01:
// 1. META: Version bump to 2.01 (project-wide alignment).
// CHANGELOG v10017 (BLEED ROUTING):
// 1. ARCHITECTURE: Added 'b_bleed' audio bus to transport Clock Noise separately from Core to Out.
// 2. LOGIC: Added 'bleedPost' parameter in NcocoOut.
//    - 0 (Pre): Bleed is mixed before the DJ Filter (gets dark).
//    - 1 (Post): Bleed is mixed after the DJ Filter (stays bright/digital).

// [opt] PRESUPUESTO (rama fix/stability-and-storage, MISMO sonido):
// 1. VARS: locales de NcocoCore de 167 a 124 (arg 64 + var 124 = 188 slots,
//    antes 231; margen bajo el tope de sclang: 25 -> 68). Todas las que se van
//    eran temporales de UN solo uso (dry, feedback, raw_mod_*, lower/upper/
//    demand/autoTrig, rawPtr/freezePos/resetPos, loBand/hiBand/dpcmRecon,
//    muLawEnc/muLawL, preampNoise, envL_raw, drift, flipState, recLogic,
//    osc_trigger) y se calculan inline en su unica sentencia. Se anaden dos
//    vars compartidos: slewX (el linexp se pedia dos veces) y bufSR (unico
//    BufSampleRate.kr). Ningun NamedControl cambia: slots 312.
// 2. UGENS: el grafo real de sclang baja de 840 a 815. Se eliminan los K2A
//    redundantes sobre senales que YA son audio-rate (gateSkipL/R x4 por canal
//    y 3 en el SendReply), se comparte un unico BufSampleRate (bufL) para
//    endL/endR (bufL y bufR tienen el mismo sr y numFrames), el OSC reutiliza
//    yellowL/R en vez de recalcular ptr/end.max(1) y el linexp duplicado pasa
//    por slewX.
// 3. ARITMETICA: division por constante -> multiplicacion por reciproco
//    (256.log, 255) y division a tasa audio -> reciproco a kr (ptr/end.max(1));
//    .pow(2) -> .squared (x*x). Son cambios de exactitud flotante, no de audio.
// 4. LIMITES MEDIDOS con sclang 3.13 real: 0 errores, wireBufs 44/64 (sin
//    cambios, 20 libres), asBytes 35978 B (-880 B), constants 61 -> 63.
// 5. Lo que NO se toca: la rama cruda del anillo, LocalIn/LocalOut 10/10, el
//    orden etapa A -> mod_pN -> etapa B, el numero de paquetes OSC ni los
//    defaults de ningun arg.

Engine_Ncoco : CroneEngine {
	var <synth_core, <synth_out;
	var <bufL, <bufR;
	var <b_tape, <b_mon, <b_bleed, <b_mod_vol, <b_mod_filt;
	var <osc_responder; 
	var <norns_addr;

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	alloc {
		var sr;
		// 1. Allocate RAM & BUSES
		// [fix] Sample rate real del servidor: 48000 en norns hardware, y el
		// que tenga el host (44100/96000) en norns-skuld. Con el literal fijo
		// la duracion y el BufRateScale no cuadraban fuera de 48 kHz.
		sr = context.server.sampleRate;
		bufL = Buffer.alloc(context.server, (sr * 60).asInteger, 1);
		bufR = Buffer.alloc(context.server, (sr * 60).asInteger, 1);
		
		// Internal Interconnects
		b_tape = Bus.audio(context.server, 2);      // Tape signal (Clean)
		b_mon = Bus.audio(context.server, 2);       // Monitor signal
		b_bleed = Bus.audio(context.server, 2);     // [NEW] Bleed signal isolated
		b_mod_vol = Bus.control(context.server, 2); 
		b_mod_filt = Bus.control(context.server, 2);
		
		norns_addr = NetAddr("127.0.0.1", 10111);
		
		// Barrier 1
		context.server.sync;
		bufL.zero; bufR.zero;
		context.server.sync;

		// -----------------------------------------------------------
		// SYNTH 1: CORE
		// -----------------------------------------------------------
		SynthDef(\NcocoCore, {
			arg bufL, bufR, inL, inR,
			bus_tape_out, bus_mon_out, bus_bleed_out, // Added bleed out
			bus_mvol_out, bus_mfilt_out,
			
			recL=0, recR=0, fbL=0.85, fbR=0.85, speedL=1.0, speedR=1.0,     
			flipL=0, flipR=0, skipL=0, skipR=0,           
			volInL=1.0, volInR=1.0,     
			
			modeL=0, modeR=0,   // 0=8bit 1=12bit 2=SBC 3=mu-law
            loopLenL=8.0, loopLenR=8.0,
			
			skipModeL=0, skipModeR=0, 
			stutterRateL=0.1, stutterRateR=0.1,
			stutterChaosL=0, stutterChaosR=0,
			driftAmt=0.005,
			
			preampL=1.0, preampR=1.0, envSlewL=0.05, envSlewR=0.05,
            ampL=1.0, ampR=1.0,
			
			p1f=0.5, p2f=0.6, p3f=0.7, p4f=0.8, p5f=0.9, p6f=1.0,
			p1chaos=0, p2chaos=0, p3chaos=0, p4chaos=0, p5chaos=0, p6chaos=0,
			p1shape=0, p2shape=0, p3shape=0, p4shape=0, p5shape=0, p6shape=0,
			// [v3.04] pBipolar: 0=Abs (rectificado) | 1=Bipolar (con signo)
			// [v3.07] pGate DESAPARECE: se elimina el modo Sample & Hold y la
			//          salida retentiva cN es SIEMPRE Track & Hold.
			pBipolar=0,
			
            globalChaos=0, 
            coco1OutMode=0, coco2OutMode=0, 
            cocoSlewL=0.1, cocoSlewR=0.1,

			slew_amp=0.05, slew_misc=0;

			// --- VARS ---
			var dest_gains = NamedControl.kr(\dest_gains, 1!24); 
			
			// Matrix Amounts
			var mod_speedL_Amts=NamedControl.kr(\mod_speedL_Amts, 0!12); 
			var mod_speedR_Amts=NamedControl.kr(\mod_speedR_Amts, 0!12);
			var mod_flipL_Amts=NamedControl.kr(\mod_flipL_Amts, 0!12); 
			var mod_flipR_Amts=NamedControl.kr(\mod_flipR_Amts, 0!12);
			var mod_skipL_Amts=NamedControl.kr(\mod_skipL_Amts, 0!12); 
			var mod_skipR_Amts=NamedControl.kr(\mod_skipR_Amts, 0!12);
			var mod_ampL_Amts=NamedControl.kr(\mod_ampL_Amts, 0!12); 
			var mod_ampR_Amts=NamedControl.kr(\mod_ampR_Amts, 0!12);
			var mod_fbL_Amts=NamedControl.kr(\mod_fbL_Amts, 0!12); 
			var mod_fbR_Amts=NamedControl.kr(\mod_fbR_Amts, 0!12);
			var mod_filtL_Amts=NamedControl.kr(\mod_filtL_Amts, 0!12); 
			var mod_filtR_Amts=NamedControl.kr(\mod_filtR_Amts, 0!12);
			var mod_recL_Amts=NamedControl.kr(\mod_recL_Amts, 0!12); 
			var mod_recR_Amts=NamedControl.kr(\mod_recR_Amts, 0!12);
			var mod_volL_Amts=NamedControl.kr(\mod_volL_Amts, 0!12); 
			var mod_volR_Amts=NamedControl.kr(\mod_volR_Amts, 0!12);
			var mod_audioInL_Amts=NamedControl.kr(\mod_audioInL_Amts, 0!12); 
			var mod_audioInR_Amts=NamedControl.kr(\mod_audioInR_Amts, 0!12);
			var mod_p1_Amts=NamedControl.kr(\mod_p1_Amts, 0!12); 
			var mod_p2_Amts=NamedControl.kr(\mod_p2_Amts, 0!12);
			var mod_p3_Amts=NamedControl.kr(\mod_p3_Amts, 0!12); 
			var mod_p4_Amts=NamedControl.kr(\mod_p4_Amts, 0!12);
			var mod_p5_Amts=NamedControl.kr(\mod_p5_Amts, 0!12); 
			var mod_p6_Amts=NamedControl.kr(\mod_p6_Amts, 0!12);

			// Logic & Signals
			var inputL_sig, inputR_sig, envL, envR;
			var p1, p2, p3, p4, p5, p6, c1, c2, c3, c4, c5, c6; 
			var b_ph1, b_ph2, b_ph3, b_ph4, b_ph5, b_ph6; 
			var out1, out2, out3, out4, out5, out6, sources_sig; 
            var p1c, p2c, p3c, p4c, p5c, p6c;
			
			// [opt] raw_mod_* se calculan inline en su Schmidt: aqui solo los resultados.
			var mod_val_flipL, mod_val_flipR;
			var mod_val_skipL, mod_val_skipR;
			var mod_val_recL, mod_val_recR;
			var mod_val_speedL, mod_val_speedR, mod_val_ampL, mod_val_ampR;
			var mod_val_fbL, mod_val_fbR, mod_val_filtL, mod_val_filtR;
			var mod_val_volL, mod_val_volR, mod_val_audioInL, mod_val_audioInR;
			var mod_p1, mod_p2, mod_p3, mod_p4, mod_p5, mod_p6;
			
			var finalRateL, finalRateR, ptrL, ptrR, readL, readR, writeL, writeR;
			var gateRecL, gateRecR, noiseL, noiseR, baseSR_L, baseSR_R, slewX, bufSR;
			var fixedFiltFreqL;
			var endL, endR, yellowL, yellowR;
			var bleedL, bleedR, baseSpeedL, baseSpeedR;
			var flipLogicL, flipLogicR;
			var feedback_in, fb_petals, fb_yellow;
			var gateSkipL, gateSkipR, finalJumpTrigL, finalJumpTrigR;
            var src11_ar, src12_ar;
			// [opt] SBC y mu-law ya no gastan vars: loBand/hiBand/dpcmRecon y
			// muLawEnc/muLawL se calculan inline en el Select de writeL/writeR.
			var muLawQuantL, muLawQuantR;
			var srTrigL, srTrigR;

			// --- CORE DSP ---
			
            feedback_in = LocalIn.ar(10);  // [v2.20] 10 channels (SBC stateless, sin noise shaping)
			fb_petals = feedback_in[0..5].tanh; 
			fb_yellow = feedback_in[6..7];

			inputL_sig = In.ar(inL); inputR_sig = In.ar(inR);
			
            inputL_sig = HPF.ar(inputL_sig, 20); inputR_sig = HPF.ar(inputR_sig, 20);
			// [opt] PinkNoise inline; .squared (x*x) en vez de .pow(2), que es mas caro.
			inputL_sig = ((inputL_sig * preampL) + PinkNoise.ar(((preampL - 6).max(0) * 0.0714).squared)).tanh;
			inputR_sig = ((inputR_sig * preampR) + PinkNoise.ar(((preampR - 6).max(0) * 0.0714).squared)).tanh;
			
			// [opt] el linexp de envSlew se pedia DOS veces por canal: va a slewX;
			// envL_raw queda inline.
			slewX = envSlewL.linexp(0, 1, 0.05, 2.5);
			envL = Amplitude.kr(inputL_sig, (slewX * 0.1).max(0.002), slewX) * 2.0;
			slewX = envSlewR.linexp(0, 1, 0.05, 2.5);
			envR = Amplitude.kr(inputR_sig, (slewX * 0.1).max(0.002), slewX) * 2.0;

			// Per-mode parameter selection. Order: 0=8bit 1=12bit 2=SBC 3=mu-law.
			// NOTE: 8bit column is the ORIGINAL 2f85646 tuning, restored.
			
			// [v2.09] ADPCM: noise 0.002, bleed 0.003, SR 22000, filt 10000, jitter 0.01
			noiseL = PinkNoise.ar(Select.kr(modeL, [0.008, 0.004, 0.002, 0.006]));
			noiseR = PinkNoise.ar(Select.kr(modeR, [0.008, 0.004, 0.002, 0.006]));
			
			baseSR_L = Select.kr(modeL, [16000, 31250, 48000, 22000]);
			baseSR_R = Select.kr(modeR, [16000, 31250, 48000, 22000]) * 1.002;
            fixedFiltFreqL = Select.kr(modeL, [7000, 12800, 16000, 11111]);
			
            inputL_sig = inputL_sig + (noiseL * 0.5); 
            inputR_sig = inputR_sig + (noiseR * 0.5);

			yellowL = DC.ar(0); yellowR = DC.ar(0);
            
            sources_sig = [fb_petals[0], fb_petals[1], fb_petals[2], fb_petals[3], fb_petals[4], fb_petals[5], K2A.ar(envL), K2A.ar(envR), fb_yellow[0], fb_yellow[1], feedback_in[8], feedback_in[9]];

            p1c = (p1chaos + globalChaos).clip(0, 1); p2c = (p2chaos + globalChaos).clip(0, 1);
            p3c = (p3chaos + globalChaos).clip(0, 1); p4c = (p4chaos + globalChaos).clip(0, 1);
            p5c = (p5chaos + globalChaos).clip(0, 1); p6c = (p6chaos + globalChaos).clip(0, 1);

			mod_p1=((sources_sig*mod_p1_Amts).sum * dest_gains[14] * 10);
			mod_p2=((sources_sig*mod_p2_Amts).sum * dest_gains[15] * 10);
			mod_p3=((sources_sig*mod_p3_Amts).sum * dest_gains[16] * 10);
			mod_p4=((sources_sig*mod_p4_Amts).sum * dest_gains[17] * 10);
			mod_p5=((sources_sig*mod_p5_Amts).sum * dest_gains[18] * 10);
			mod_p6=((sources_sig*mod_p6_Amts).sum * dest_gains[19] * 10);

			b_ph1 = Phasor.ar(0, (p1f + mod_p1).abs * SampleDur.ir, 0, 1); 
			// [v3.04] Polaridad. La rampa rectificada se calcula igual que en v3.03 y
			// despues se RE-CENTRA reutilizando la misma variable: pBipolar=0 devuelve
			// la propia pN (abs, 0..1); pBipolar=1 devuelve 2*pN-1 (con signo, -1..+1).
			// [v3.05] POR QUE 2p-1 Y NO p-0.5: p-0.5 dejaba el rango en +-0.5, pero
			// Abs llega a 1.0. Como la matriz aplica .tanh (fb_petals), en Abs el
			// pico era tanh(1)=0.76 y con p-0.5 se quedaba en tanh(0.5)=0.46, el
			// 61% del pico de Abs (un 39% menos de recorrido), y la bipolaridad
			// "se oia floja". 2p-1 devuelve el pico a tanh(1)=0.76 (el 100%) y
			// pone el CERO exactamente en el centro (p=0.5 -> 0), que es lo que
			// se espera de un bipolar.
			// Reutilizar pN en vez de crear rN..rN cuesta 0 vars, que es justo el
			// presupuesto que ya se toco una vez (ver nota v3.04 en la cabecera).
			// Beneficio: p1 con signo alimenta directamente el acoplamiento de p2, asi
			// que la bipolaridad se propaga sola por todo el anillo.
			p1 = ((b_ph1 + (fb_petals[5] * p1c.pow(3) * 4.0)).wrap(0,1) * 2 - 1).abs; p1 = Select.ar(pBipolar, [p1, p1 * 2 - 1]);
			b_ph2 = Phasor.ar(0, (p2f + mod_p2).abs * SampleDur.ir, 0, 1); p2 = ((b_ph2 + (p1 * p2c.pow(3) * 4.0)).wrap(0,1) * 2 - 1).abs; p2 = Select.ar(pBipolar, [p2, p2 * 2 - 1]);
			b_ph3 = Phasor.ar(0, (p3f + mod_p3).abs * SampleDur.ir, 0, 1); p3 = ((b_ph3 + (p2 * p3c.pow(3) * 4.0)).wrap(0,1) * 2 - 1).abs; p3 = Select.ar(pBipolar, [p3, p3 * 2 - 1]);
			b_ph4 = Phasor.ar(0, (p4f + mod_p4).abs * SampleDur.ir, 0, 1); p4 = ((b_ph4 + (p3 * p4c.pow(3) * 4.0)).wrap(0,1) * 2 - 1).abs; p4 = Select.ar(pBipolar, [p4, p4 * 2 - 1]);
			b_ph5 = Phasor.ar(0, (p5f + mod_p5).abs * SampleDur.ir, 0, 1); p5 = ((b_ph5 + (p4 * p5c.pow(3) * 4.0)).wrap(0,1) * 2 - 1).abs; p5 = Select.ar(pBipolar, [p5, p5 * 2 - 1]);
			b_ph6 = Phasor.ar(0, (p6f + mod_p6).abs * SampleDur.ir, 0, 1); p6 = ((b_ph6 + (p5 * p6c.pow(3) * 4.0)).wrap(0,1) * 2 - 1).abs; p6 = Select.ar(pBipolar, [p6, p6 * 2 - 1]);
			
			// [v3.07] LA SALIDA RETENTIVA ES SIEMPRE TRACK & HOLD. Se elimina el modo
			// Sample & Hold (decision del autor): el parametro global "Petal
			// S&H/T&H" desaparece del menu y con el el Latch, el Select de eleccion
			// y los seis relojes t1..t6, que solo existian para el Latch.
			//
			// T&H sigue pN mientras b_phN este por encima de 0.5 y congela el
			// ultimo valor en la segunda mitad: reloj de servicio 50/50 exacto,
			// tomado de la propia fase del petal. Lag de 4 ms suaviza el borde del
			// gate. El par (valor, reloj) es exactamente el de la rama T&H de
			// v3.04, asi que el sonido con Shape=Castle es el mismo de ahi.
			//
			// AHORRO: -18 ugens (6 Select + 6 Latch + 6 Trig1) y -6 vars (t1..t6).
			// El reloj del T&H sigue siendo la fase del propio petal, que ya se
			// calculaba para la onda, asi que no hace falta anadir nada.
			c1=Lag.ar(Gate.ar(p6,b_ph1>0.5),0.004);
			c2=Lag.ar(Gate.ar(p1,b_ph2>0.5),0.004);
			c3=Lag.ar(Gate.ar(p2,b_ph3>0.5),0.004);
			c4=Lag.ar(Gate.ar(p3,b_ph4>0.5),0.004);
			c5=Lag.ar(Gate.ar(p4,b_ph5>0.5),0.004);
			c6=Lag.ar(Gate.ar(p5,b_ph6>0.5),0.004);
			out1=Select.ar(p1shape,[p1,c1]); out2=Select.ar(p2shape,[p2,c2]); out3=Select.ar(p3shape,[p3,c3]);
			out4=Select.ar(p4shape,[p4,c4]); out5=Select.ar(p5shape,[p5,c5]); out6=Select.ar(p6shape,[p6,c6]);
			// [v3.06] ETAPA B: LOS DESTINOS LEEN EL PETALO CON EL SHAPE APLICADO.
			//
			// QUE PASABA: la matriz leia siempre la rama cruda, la que escribe
			// LocalOut, asi que Shape SOLO afectaba al OSC /update. Con "Castle"
			// el display dibujaba escalones y el sonido seguia siendo el
			// triangulo: el parametro era decorativo desde 7737aaa (v2.52),
			// donde las DOS etapas de sources_sig se colapsaron en una. En el
			// diseno original (b13f4da) habia dos: la cruda alimentaba la
			// frecuencia de los petalos y la de outN los destinos de audio.
			// Esta linea la restaura.
			//
			// POR QUE LA FRECUENCIA DE LOS PETALOS SIGUE CON LA RAMA CRUDA:
			// mod_pN se calcula ANTES de esta linea y alimenta la fase del
			// propio petal. Si leyera outN (valor del bloque ACTUAL) habria un
			// lazo algebraico petal -> sources_sig -> mod_pN -> petal sin
			// retardo, y SuperCollider no puede construir eso. El retardo de un
			// bloque de fb_petals es justo lo que rompe el lazo, y por eso NO se
			// toca. El acoplamiento del anillo (fb_petals[5] en p1) tambien
			// sigue crudo: el anillo es el GENERADOR y Shape es un filtro de
			// SALIDA, no parte del oscilador.
			//
			// POR QUE .tanh: es el mismo acondicionamiento que ya tenia la rama
			// cruda (fb_petals = feedback_in[0..5].tanh). Mantenerlo deja el pico
			// en 0.76 y el caracter actual intacto; quitarlo haria que la
			// modulacion llegase un 24% mas fuerte. Con Shape=Tri (el default)
			// outN == pN, asi que para quien no toca Shape lo unico que cambia es
			// el retardo de un bloque (~1.3 ms a 48 kHz): inaudible. Quien no usa
			// Shape no oye nada distinto, y quien lo usa por fin lo oye.
			//
			// COSTE: +8 ugen (6 tanh + los 2 K2A duplicados). 0 vars, 0 canales
			// LocalIn/LocalOut y 0 paquetes OSC: se REUTILIZA sources_sig, que a
			// partir de aqui ya no hace falta en su version cruda.
			sources_sig = [out1.tanh, out2.tanh, out3.tanh, out4.tanh, out5.tanh, out6.tanh, K2A.ar(envL), K2A.ar(envR), fb_yellow[0], fb_yellow[1], feedback_in[8], feedback_in[9]];

			
			mod_val_speedL=((sources_sig*mod_speedL_Amts).sum * dest_gains[0]).tanh.lag(0.01);
			mod_val_speedR=((sources_sig*mod_speedR_Amts).sum * dest_gains[7]).tanh.lag(0.01);

            // [opt] driftL/R inline en baseSpeed; raw_mod_flip inline en Schmidt;
            // flipStateL/R era una copia de flipLogicL/R (el OSC usa flipLogic).
            baseSpeedL = (speedL + mod_val_speedL + LFDNoise3.ar(0.08, driftAmt)).lag(0.01);
			baseSpeedR = (speedR + mod_val_speedR + LFDNoise3.ar(0.08, driftAmt)).lag(0.01);

			mod_val_flipL = Slew.ar(Schmidt.ar((sources_sig*mod_flipL_Amts).sum * dest_gains[4], 0.6, 0.4), 10000, 20) > 0.01;
			mod_val_flipR = Slew.ar(Schmidt.ar((sources_sig*mod_flipR_Amts).sum * dest_gains[11], 0.6, 0.4), 10000, 20) > 0.01;
            flipLogicL = (flipL + mod_val_flipL).mod(2); flipLogicR = (flipR + mod_val_flipR).mod(2);

			finalRateL = Select.ar(flipLogicL > 0.5, [baseSpeedL, baseSpeedL * -1]);
			finalRateR = Select.ar(flipLogicR > 0.5, [baseSpeedR, baseSpeedR * -1]);
			
			// [opt] UN solo BufSampleRate.kr(bufL) para los dos canales: bufL y bufR se
			// asignan con el mismo sr y el mismo numFrames en alloc (mismo valor exacto).
			bufSR = BufSampleRate.kr(bufL);
			endL = (loopLenL.lag(0.1) * bufSR).min(BufFrames.kr(bufL));
			endR = (loopLenR.lag(0.1) * bufSR).min(BufFrames.kr(bufL));
            
			mod_val_skipL = Slew.ar(Schmidt.ar((sources_sig*mod_skipL_Amts).sum * dest_gains[5], 0.6, 0.4), 10000, 20) > 0.01;
			mod_val_skipR = Slew.ar(Schmidt.ar((sources_sig*mod_skipR_Amts).sum * dest_gains[12], 0.6, 0.4), 10000, 20) > 0.01;

			gateSkipL = ((skipL + mod_val_skipL) > 0.5); gateSkipR = ((skipR + mod_val_skipR) > 0.5);
			// [opt] gateSkipL/R YA son audio-rate (vienen de Slew.ar): K2A.ar() era un ugen
			// de mas, repetido 4 veces por canal. Se usa la senal directa.
			// lower/upper/demand/autoTrig/rawPtr/freezePos/resetPos inline (un solo uso).
			finalJumpTrigL = Select.ar(skipModeL, [Changed.ar(gateSkipL), TDuty.ar(Dwhite(stutterRateL - (stutterChaosL * (stutterRateL - 0.001)), stutterRateL + (stutterChaosL * (0.350 - stutterRateL))), reset: gateSkipL) * gateSkipL]);
			finalJumpTrigR = Select.ar(skipModeR, [Changed.ar(gateSkipR), TDuty.ar(Dwhite(stutterRateR - (stutterChaosR * (stutterRateR - 0.001)), stutterRateR + (stutterChaosR * (0.350 - stutterRateR))), reset: gateSkipR) * gateSkipR]);

			ptrL = Phasor.ar(finalJumpTrigL, finalRateL * BufRateScale.kr(bufL), 0, endL, Select.ar(skipModeL, [TRand.ar(0, endL, finalJumpTrigL), Latch.ar(fb_yellow[0] * endL, gateSkipL)]));
			ptrR = Phasor.ar(finalJumpTrigR, finalRateR * BufRateScale.kr(bufR), 0, endR, Select.ar(skipModeR, [TRand.ar(0, endR, finalJumpTrigR), Latch.ar(fb_yellow[1] * endR, gateSkipR)]));
			
			// [opt] division a tasa audio -> reciproco (calculado a kr) y multiplicacion.
			yellowL = ptrL * endL.max(1).reciprocal; yellowR = ptrR * endR.max(1).reciprocal;
			
            // Bleed Logic (inlined bleedAmp) — [v2.09] ADPCM: 0.003
			bleedL = SinOsc.ar((baseSR_L * finalRateL.abs).clip(20, 20000)) * Select.kr(modeL, [0.0025, 0.001, 0.003, 0.0011]);
			bleedR = SinOsc.ar((baseSR_R * finalRateR.abs).clip(20, 20000)) * Select.kr(modeR, [0.0025, 0.001, 0.003, 0.0011]);

			// [v2.09] ADPCM: interpolation=1 (same as 8-bit)
			// interpolation was 1 + (1 - flags) = 1 for every previous mode; kept at 1.
			readL = BufRd.ar(1, bufL, ptrL, loop:1, interpolation: 1);
			readR = BufRd.ar(1, bufR, ptrR, loop:1, interpolation: 1);
			
            readL = readL + (noiseL * 0.5);
            readR = readR + (noiseR * 0.5);

            // Coco Env Logic (inlined relCo/atkCo/envFb)
            // [opt] el linexp se pedia DOS veces por canal: va a slewX (1 ugen menos).
            slewX = cocoSlewL.linexp(0, 1, 0.05, 2.5);
            src11_ar = Select.ar(coco1OutMode, [K2A.ar(Amplitude.kr(LeakDC.ar(readL), (slewX * 0.1).max(0.002), slewX) * 2.0), readL]);
            slewX = cocoSlewR.linexp(0, 1, 0.05, 2.5);
            src12_ar = Select.ar(coco2OutMode, [K2A.ar(Amplitude.kr(LeakDC.ar(readR), (slewX * 0.1).max(0.002), slewX) * 2.0), readR]);
            
            // Calc Modulations for Output
			mod_val_ampL=((sources_sig*mod_ampL_Amts).sum * dest_gains[1]).tanh.lag(slew_amp);
			mod_val_ampR=((sources_sig*mod_ampR_Amts).sum * dest_gains[8]).tanh.lag(slew_amp);
			mod_val_fbL=((sources_sig*mod_fbL_Amts).sum * dest_gains[2]).tanh.lag(slew_amp);
			mod_val_fbR=((sources_sig*mod_fbR_Amts).sum * dest_gains[9]).tanh.lag(slew_amp);
			mod_val_filtL=((sources_sig*mod_filtL_Amts).sum * dest_gains[3]).tanh.lag(slew_misc);
			mod_val_filtR=((sources_sig*mod_filtR_Amts).sum * dest_gains[10]).tanh.lag(slew_misc);
			mod_val_volL=((sources_sig*mod_volL_Amts).sum * dest_gains[20]).tanh.lag(slew_amp);
			mod_val_volR=((sources_sig*mod_volR_Amts).sum * dest_gains[21]).tanh.lag(slew_amp);
			mod_val_audioInL = LeakDC.ar((sources_sig*mod_audioInL_Amts).sum);
			mod_val_audioInL = (mod_val_audioInL * dest_gains[22] * 4.0).tanh;
			mod_val_audioInR = LeakDC.ar((sources_sig*mod_audioInR_Amts).sum);
			mod_val_audioInR = (mod_val_audioInR * dest_gains[23] * 4.0).tanh;
            
			mod_val_recL = Slew.ar(Schmidt.ar((sources_sig*mod_recL_Amts).sum * dest_gains[6], 0.6, 0.4), 10000, 20) > 0.01;
			mod_val_recR = Slew.ar(Schmidt.ar((sources_sig*mod_recR_Amts).sum * dest_gains[13], 0.6, 0.4), 10000, 20) > 0.01;

			// [opt] recLogicL/R y raw_mod_rec inline (se usaban una sola vez).
			gateRecL = Select.ar((recL + mod_val_recL).mod(2) > 0.5, [K2A.ar(0), K2A.ar(1)]);
			gateRecR = Select.ar((recR + mod_val_recR).mod(2) > 0.5, [K2A.ar(0), K2A.ar(1)]);

			// [opt] dry y feedback inline (cada uno se usaba en una sola linea).
			writeL = ((inputL_sig * (volInL + mod_val_ampL).clip(0, 2)) + mod_val_audioInL) * gateRecL
				+ LPF.ar(readL * (fbL + mod_val_fbL).clip(0, 1.2) * 1.15, fixedFiltFreqL).softclip;
			writeR = ((inputR_sig * (volInR + mod_val_ampR).clip(0, 2)) + mod_val_audioInR) * gateRecR
				+ LPF.ar(readR * (fbR + mod_val_fbR).clip(0, 1.2) * 1.15, fixedFiltFreqL * 1.04).softclip;
			
// mu-law 8-bit companding (used when modeL==3)
			// [opt] division por constante -> multiplicacion por reciproco (256.log, 255).
			// muLawEnc y muLawL quedan inline en el Select (se usaban una sola vez).
			muLawQuantL = (writeL.sign * (1 + (255 * writeL.abs)).log * 256.log.reciprocal).round(2/255);
			muLawQuantR = (writeR.sign * (1 + (255 * writeR.abs)).log * 256.log.reciprocal).round(2/255);
			
// ============ SBC v2.20 — Sub-Band Coding, 2 bandas, 48kHz nativo, 10+5 bits ============
// Modo activo cuando bitDepthL/R >= 14 (isAdpcmL/isAdpcmR).
// Crossover LPF+HPF @ 6.8kHz (suma plana garantizada — LPF.ar+HPF.ar = identidad).
// Banda baja: 10 bits + TPDF dither. Banda alta: 5 bits + TPDF dither.
// Feedforward puro, sin bloques, sin feedback, sin LocalIn/Out extra.

// srTrigL/R compartidos con 8-bit/μ-law (sin cambios).
srTrigL = Impulse.ar((baseSR_L * finalRateL.abs).clip(100, 48000) * (1 + WhiteNoise.ar(Select.kr(modeL, [0.02, 0.004, 0.01, 0.011]))));
srTrigR = Impulse.ar((baseSR_R * finalRateR.abs).clip(100, 48000) * (1 + WhiteNoise.ar(Select.kr(modeR, [0.02, 0.004, 0.01, 0.011]))));

// SBC 2-bandas: crossover 6.8kHz, cuantización independiente por banda
// [opt] loBand/hiBand/dpcmRecon se usaban UNA vez: inline en el Select de abajo.
// Cuantizacion: banda baja 10 bits (step=2^-9), banda alta 5 bits (step=2^-4) — sin dither

			// Quantization per mode. modeL/modeR is used DIRECTLY as the Select index,
			// so the menu selection can never desync from the audio branch again.
			//   0=8bit (restored from 2f85646)  1=12bit  2=SBC  3=mu-law
			writeL = Select.ar(modeL, [
				Latch.ar(writeL.round(0.5 ** 8),  srTrigL),  // 0: 8-bit  (ORIGINAL tuning)
				Latch.ar(writeL.round(0.5 ** 12), srTrigL),  // 1: 12-bit
				LPF.ar(writeL, 6800).round(2 ** (-9)) + HPF.ar(writeL, 6800).round(2 ** (-4)), // 2: SBC (48kHz nativo, sin Latch)
				Latch.ar(muLawQuantL.sign * ((muLawQuantL.abs * 256.log).exp - 1) * 255.reciprocal, srTrigL) // 3: mu-law (22kHz)
			]);
			writeR = Select.ar(modeR, [
				Latch.ar(writeR.round(0.5 ** 8),  srTrigR),
				Latch.ar(writeR.round(0.5 ** 12), srTrigR),
				LPF.ar(writeR, 6800).round(2 ** (-9)) + HPF.ar(writeR, 6800).round(2 ** (-4)),
				Latch.ar(muLawQuantR.sign * ((muLawQuantR.abs * 256.log).exp - 1) * 255.reciprocal, srTrigR)
			]);
			
			// [fix] Sanitize antes de BufWr: un NaN/inf no debe quedar grabado
			// en el buffer de cinta (y reinyectarse luego por el feedback).
			writeL = Sanitize.ar(writeL);
			writeR = Sanitize.ar(writeR);
			BufWr.ar(writeL, bufL, ptrL); BufWr.ar(writeR, bufR, ptrR);

			// [v2.20] LocalOut: 10 channels (SBC stateless)
			LocalOut.ar([p1, p2, p3, p4, p5, p6, yellowL, yellowR, src11_ar, src12_ar]);
			// [opt] 1) A2K.kr(yellowL/R) en vez de ptr/end.max(1): yellowL ES ptrL/endL.max(1),
			//    ya calculado, asi no se repiten max+reciproco. 2) flipLogicL/R, skip y
			//    finalRateL/R ya son audio-rate: K2A.ar() sobraba (6 ugens de mas).
			SendReply.kr(Impulse.kr(30), '/update', [A2K.kr(yellowL), A2K.kr(yellowR), A2K.kr(gateRecL), A2K.kr(gateRecR), flipLogicL, flipLogicR, (skipL + mod_val_skipL).clip(0,1), (skipR + mod_val_skipR).clip(0,1), A2K.kr(out1), A2K.kr(out2), A2K.kr(out3), A2K.kr(out4), A2K.kr(out5), A2K.kr(out6), envL, envR, A2K.kr(yellowL), A2K.kr(yellowR), finalRateL, finalRateR, A2K.kr(Amplitude.ar(readL*ampL)), A2K.kr(Amplitude.ar(readR*ampR)), A2K.kr(src11_ar), A2K.kr(src12_ar)]);

            // BRIDGE: OUTPUT TO BUSES (inlined clean_preamp)
            Out.ar(bus_tape_out, [readL, readR]);
            Out.ar(bus_mon_out, [inputL_sig + mod_val_audioInL, inputR_sig + mod_val_audioInR]);
            Out.ar(bus_bleed_out, [bleedL, bleedR]);
            Out.kr(bus_mvol_out, [mod_val_volL, mod_val_volR]);
            Out.kr(bus_mfilt_out, [mod_val_filtL, mod_val_filtR]);

		}).add;

		// -----------------------------------------------------------
		// SYNTH 2: OUT (Mix, Filter, Amp)
		// -----------------------------------------------------------
		SynthDef(\NcocoOut, {
            arg out, bus_tape_in, bus_mon_in, bus_bleed_in,
            bus_mvol_in, bus_mfilt_in,
            filtL=0, filtR=0, ampL=1.0, ampR=1.0, panL= -0.5, panR=0.5, monitorLevel=0,
            bleedPost=0,
            djFilterType=0;

            var readL, readR, monL, monR, bleedL, bleedR;
            var mod_vol, mod_filt;
            var mod_val_volL, mod_val_volR, mod_val_filtL, mod_val_filtR;
            var totalFiltL, totalFiltR;
            var lpfFreqL, hpfFreqL, lpfFreqR, hpfFreqR;
            var classicL, classicR, dfm1L, dfm1R;
            var finalVolL, finalVolR;
            var master_out;
            var tape_in, mon_in, bleed_in;
            var sigL, sigR;

            // --- CODE BODY ---
            tape_in = In.ar(bus_tape_in, 2);
            readL = tape_in[0]; readR = tape_in[1];
            
            mon_in = In.ar(bus_mon_in, 2);
            monL = mon_in[0]; monR = mon_in[1];
            
            bleed_in = In.ar(bus_bleed_in, 2);
            bleedL = bleed_in[0]; bleedR = bleed_in[1];

            mod_vol = In.kr(bus_mvol_in, 2);
            mod_val_volL = mod_vol[0]; mod_val_volR = mod_vol[1];

            mod_filt = In.kr(bus_mfilt_in, 2);
            mod_val_filtL = mod_filt[0]; mod_val_filtR = mod_filt[1];

			totalFiltL = (filtL + mod_val_filtL).clip(-1, 1);
			totalFiltR = (filtR + mod_val_filtR).clip(-1, 1);

            // [NEW] Bleed Routing Logic
            // Pre-Filter Mix
            sigL = readL + (bleedL * (1.0 - bleedPost));
            sigR = readR + (bleedR * (1.0 - bleedPost));

            // [v2.04] DJ Filter with Classic/DFM1 selection
            // Frequency calculations (identical for both paths)
            lpfFreqL = (totalFiltL.min(0)+1).linexp(0,1,100,20000);
            hpfFreqL = totalFiltL.max(0).linexp(0,1,20,15000);
            lpfFreqR = (totalFiltR.min(0)+1).linexp(0,1,100,20000);
            hpfFreqR = totalFiltR.max(0).linexp(0,1,20,15000);

            // Classic path (original LPF/HPF, 12dB/oct each)
            classicL = HPF.ar(LPF.ar(sigL, lpfFreqL), hpfFreqL);
            classicR = HPF.ar(LPF.ar(sigR, lpfFreqR), hpfFreqR);

            dfm1L = DFM1.ar(sigL * 0.7, lpfFreqL, 0, 1.0, 0, 0.0003);
            dfm1L = DFM1.ar(dfm1L, lpfFreqL, 0, 1.0, 0, 0.0003);
            dfm1L = HPF.ar(dfm1L, hpfFreqL) * 0.32;
            dfm1R = DFM1.ar(sigR * 0.7, lpfFreqR, 0, 1.0, 0, 0.0003);
            dfm1R = DFM1.ar(dfm1R, lpfFreqR, 0, 1.0, 0, 0.0003);
            dfm1R = HPF.ar(dfm1R, hpfFreqR) * 0.32;

			sigL = Select.ar(totalFiltL.abs < 0.05, [
				Select.ar(djFilterType, [classicL, dfm1L]),
				sigL
			]);
			sigR = Select.ar(totalFiltR.abs < 0.05, [
				Select.ar(djFilterType, [classicR, dfm1R]),
				sigR
			]);
            
            // Post-Filter Mix
            sigL = sigL + (bleedL * bleedPost);
            sigR = sigR + (bleedR * bleedPost);
            
            finalVolL = (ampL + mod_val_volL).clip(0, 2); 
            finalVolR = (ampR + mod_val_volR).clip(0, 2);
            
			master_out = Pan2.ar(sigL*finalVolL, panL) + Pan2.ar(sigR*finalVolR, panR);
            
            Out.ar(out, Limiter.ar(master_out + [monL * monitorLevel, monR * monitorLevel], 0.95)); 
        }).add;

		// BARRIER 2
		context.server.sync;
		
        // INSTANTIATE SPLIT SYNTHS
		synth_core = Synth.new(\NcocoCore, [
            \bufL, bufL, \bufR, bufR, \inL, context.in_b[0].index, \inR, context.in_b[1].index,
            \bus_tape_out, b_tape.index, \bus_mon_out, b_mon.index,
            \bus_bleed_out, b_bleed.index,
            \bus_mvol_out, b_mod_vol.index, \bus_mfilt_out, b_mod_filt.index,
            \ampL, 1.0, \ampR, 1.0 
        ], context.xg, \addToHead);
        
        synth_out = Synth.new(\NcocoOut, [
            \out, context.out_b.index,
            \bus_tape_in, b_tape.index, \bus_mon_in, b_mon.index,
            \bus_bleed_in, b_bleed.index,
            \bus_mvol_in, b_mod_vol.index, \bus_mfilt_in, b_mod_filt.index
        ], context.xg, \addToTail);

		// [FIX v10016] OSCFunc Promiscuous Mode (nil srcID)
		// [fix] Reutiliza el unico NetAddr creado en alloc (norns_addr).
		osc_responder = OSCFunc({ |msg| norns_addr.sendMsg("/update", *msg.drop(3)); }, '/update', nil).fix;

        // COMMANDS MAPPING (Split Routing)
		this.addCommand("clear_tape", "i", { |msg| var b=if(msg[1]==0,{bufL},{bufR}); b.zero; });
		this.addCommand("dest_gains", "ffffffffffffffffffffffff", { |msg| synth_core.setn(\dest_gains, msg.drop(1)) });
		
		this.addCommand("write_tape", "isf", { |msg| 
			var b=if(msg[1]==1,{bufL},{bufR}); 
			var len_frames = (msg[3] * context.server.sampleRate).asInteger;
			b.write(msg[2], "wav", "int16", numFrames: len_frames); 
		});
		
		this.addCommand("read_tape", "is", { |msg| 
			var target_buf = if(msg[1]==1,{bufL},{bufR}); 
			var path = msg[2];
			var maxFrames = target_buf.numFrames; 
			if(File.exists(path)) {
				Buffer.read(context.server, path, 0, maxFrames, action: { |temp|
					temp.copyData(target_buf, 0, 0, temp.numFrames);
					norns_addr.sendMsg("/buffer_info", msg[1], temp.numFrames / context.server.sampleRate.asFloat);
					temp.free;
				});
			}
		});

        // PARAMS -> CORE
        this.addCommand("coco1_out_mode", "i", { |msg| synth_core.set(\coco1OutMode, msg[1]) });
        this.addCommand("coco2_out_mode", "i", { |msg| synth_core.set(\coco2OutMode, msg[1]) });
        this.addCommand("global_chaos", "f", { |msg| synth_core.set(\globalChaos, msg[1]) });
        this.addCommand("cocoSlewL", "f", { |msg| synth_core.set(\cocoSlewL, msg[1]) });
        this.addCommand("cocoSlewR", "f", { |msg| synth_core.set(\cocoSlewR, msg[1]) });
		this.addCommand("skipModeL", "i", { |msg| synth_core.set(\skipModeL, msg[1]) });
		this.addCommand("skipModeR", "i", { |msg| synth_core.set(\skipModeR, msg[1]) });
		this.addCommand("stutterRateL", "f", { |msg| synth_core.set(\stutterRateL, msg[1]) });
		this.addCommand("stutterRateR", "f", { |msg| synth_core.set(\stutterRateR, msg[1]) });
		this.addCommand("stutterChaosL", "f", { |msg| synth_core.set(\stutterChaosL, msg[1]) });
		this.addCommand("stutterChaosR", "f", { |msg| synth_core.set(\stutterChaosR, msg[1]) });
		this.addCommand("driftAmt", "f", { |msg| synth_core.set(\driftAmt, msg[1]) });
        this.addCommand("loopLenL", "f", { |msg| synth_core.set(\loopLenL, msg[1]) });
        this.addCommand("loopLenR", "f", { |msg| synth_core.set(\loopLenR, msg[1]) });
		this.addCommand("speedL", "f", { |msg| synth_core.set(\speedL, msg[1]) });
		this.addCommand("speedR", "f", { |msg| synth_core.set(\speedR, msg[1]) });
		this.addCommand("fbL", "f", { |msg| synth_core.set(\fbL, msg[1]) });
		this.addCommand("fbR", "f", { |msg| synth_core.set(\fbR, msg[1]) });
		this.addCommand("volInL", "f", { |msg| synth_core.set(\volInL, msg[1]) });
		this.addCommand("volInR", "f", { |msg| synth_core.set(\volInR, msg[1]) });
		this.addCommand("recL", "i", { |msg| synth_core.set(\recL, msg[1]) });
		this.addCommand("recR", "i", { |msg| synth_core.set(\recR, msg[1]) });
		this.addCommand("flipL", "i", { |msg| synth_core.set(\flipL, msg[1]) });
		this.addCommand("flipR", "i", { |msg| synth_core.set(\flipR, msg[1]) });
		this.addCommand("skipL", "i", { |msg| synth_core.set(\skipL, msg[1]) });
		this.addCommand("skipR", "i", { |msg| synth_core.set(\skipR, msg[1]) });
		this.addCommand("modeL", "i", { |msg| synth_core.set(\modeL, msg[1]) });
		this.addCommand("modeR", "i", { |msg| synth_core.set(\modeR, msg[1]) });
		this.addCommand("preampL", "f", { |msg| synth_core.set(\preampL, msg[1]) });
		this.addCommand("preampR", "f", { |msg| synth_core.set(\preampR, msg[1]) });
		this.addCommand("envSlewL", "f", { |msg| synth_core.set(\envSlewL, msg[1]) });
		this.addCommand("envSlewR", "f", { |msg| synth_core.set(\envSlewR, msg[1]) });

		this.addCommand("p1f", "f", { |msg| synth_core.set(\p1f, msg[1]) });
		this.addCommand("p2f", "f", { |msg| synth_core.set(\p2f, msg[1]) });
		this.addCommand("p3f", "f", { |msg| synth_core.set(\p3f, msg[1]) });
		this.addCommand("p4f", "f", { |msg| synth_core.set(\p4f, msg[1]) });
		this.addCommand("p5f", "f", { |msg| synth_core.set(\p5f, msg[1]) });
		this.addCommand("p6f", "f", { |msg| synth_core.set(\p6f, msg[1]) });
		this.addCommand("p1chaos", "f", { |msg| synth_core.set(\p1chaos, msg[1]) });
		this.addCommand("p2chaos", "f", { |msg| synth_core.set(\p2chaos, msg[1]) });
		this.addCommand("p3chaos", "f", { |msg| synth_core.set(\p3chaos, msg[1]) });
		this.addCommand("p4chaos", "f", { |msg| synth_core.set(\p4chaos, msg[1]) });
		this.addCommand("p5chaos", "f", { |msg| synth_core.set(\p5chaos, msg[1]) });
		this.addCommand("p6chaos", "f", { |msg| synth_core.set(\p6chaos, msg[1]) });
		this.addCommand("p1shape", "f", { |msg| synth_core.set(\p1shape, msg[1]) });
		this.addCommand("p2shape", "f", { |msg| synth_core.set(\p2shape, msg[1]) });
		this.addCommand("p3shape", "f", { |msg| synth_core.set(\p3shape, msg[1]) });
		this.addCommand("p4shape", "f", { |msg| synth_core.set(\p4shape, msg[1]) });
		this.addCommand("p5shape", "f", { |msg| synth_core.set(\p5shape, msg[1]) });
		this.addCommand("p6shape", "f", { |msg| synth_core.set(\p6shape, msg[1]) });

		// [v3.04] Tipo "i" a proposito: pBipolar es un indice de Select. Un float
		// casi-1 (0.9999999) caeria fuera de rango en el indice; "i" garantiza
		// exactamente 0.0 o 1.0. Mismo criterio que modeL/R, recL/R, coco1_out_mode.
		// [v3.07] p_gate desaparece con el modo S&H (ver el bloque de cN).
		this.addCommand("p_bipolar", "i", { |msg| synth_core.set(\pBipolar, msg[1]) });

        // PARAMS -> OUT
		this.addCommand("filtL", "f", { |msg| synth_out.set(\filtL, msg[1]) });
		this.addCommand("filtR", "f", { |msg| synth_out.set(\filtR, msg[1]) });
		this.addCommand("panL", "f", { |msg| synth_out.set(\panL, msg[1]) });
		this.addCommand("panR", "f", { |msg| synth_out.set(\panR, msg[1]) });
		this.addCommand("monitorLevel", "f", { |msg| synth_out.set(\monitorLevel, msg[1]) });
        this.addCommand("bleedPost", "f", { |msg| synth_out.set(\bleedPost, msg[1]) });
        this.addCommand("dj_filter_type", "f", { |msg| synth_out.set(\djFilterType, msg[1]) });

        // PARAMS -> BOTH (Amp controls visual in Core and audio in Out)
        this.addCommand("ampL", "f", { |msg| 
            synth_core.set(\ampL, msg[1]); 
            synth_out.set(\ampL, msg[1]); 
        });
        this.addCommand("ampR", "f", { |msg| 
            synth_core.set(\ampR, msg[1]); 
            synth_out.set(\ampR, msg[1]); 
        });

        // MODULATION MATRICES (All Core)
		this.addCommand("mod_speedL", "ffffffffffff", { |msg| synth_core.setn(\mod_speedL_Amts, msg.drop(1)) });
		this.addCommand("mod_speedR", "ffffffffffff", { |msg| synth_core.setn(\mod_speedR_Amts, msg.drop(1)) });
		this.addCommand("mod_flipL", "ffffffffffff", { |msg| synth_core.setn(\mod_flipL_Amts, msg.drop(1)) });
		this.addCommand("mod_flipR", "ffffffffffff", { |msg| synth_core.setn(\mod_flipR_Amts, msg.drop(1)) });
		this.addCommand("mod_skipL", "ffffffffffff", { |msg| synth_core.setn(\mod_skipL_Amts, msg.drop(1)) });
		this.addCommand("mod_skipR", "ffffffffffff", { |msg| synth_core.setn(\mod_skipR_Amts, msg.drop(1)) });
		this.addCommand("mod_ampL", "ffffffffffff", { |msg| synth_core.setn(\mod_ampL_Amts, msg.drop(1)) });
		this.addCommand("mod_ampR", "ffffffffffff", { |msg| synth_core.setn(\mod_ampR_Amts, msg.drop(1)) });
		this.addCommand("mod_fbL", "ffffffffffff", { |msg| synth_core.setn(\mod_fbL_Amts, msg.drop(1)) });
		this.addCommand("mod_fbR", "ffffffffffff", { |msg| synth_core.setn(\mod_fbR_Amts, msg.drop(1)) });
		this.addCommand("mod_filtL", "ffffffffffff", { |msg| synth_core.setn(\mod_filtL_Amts, msg.drop(1)) });
		this.addCommand("mod_filtR", "ffffffffffff", { |msg| synth_core.setn(\mod_filtR_Amts, msg.drop(1)) });
		this.addCommand("mod_recL", "ffffffffffff", { |msg| synth_core.setn(\mod_recL_Amts, msg.drop(1)) });
		this.addCommand("mod_recR", "ffffffffffff", { |msg| synth_core.setn(\mod_recR_Amts, msg.drop(1)) });
		this.addCommand("mod_volL", "ffffffffffff", { |msg| synth_core.setn(\mod_volL_Amts, msg.drop(1)) });
		this.addCommand("mod_volR", "ffffffffffff", { |msg| synth_core.setn(\mod_volR_Amts, msg.drop(1)) });
		this.addCommand("mod_p1", "ffffffffffff", { |msg| synth_core.setn(\mod_p1_Amts, msg.drop(1)) });
		this.addCommand("mod_p2", "ffffffffffff", { |msg| synth_core.setn(\mod_p2_Amts, msg.drop(1)) });
		this.addCommand("mod_p3", "ffffffffffff", { |msg| synth_core.setn(\mod_p3_Amts, msg.drop(1)) });
		this.addCommand("mod_p4", "ffffffffffff", { |msg| synth_core.setn(\mod_p4_Amts, msg.drop(1)) });
		this.addCommand("mod_p5", "ffffffffffff", { |msg| synth_core.setn(\mod_p5_Amts, msg.drop(1)) });
		this.addCommand("mod_p6", "ffffffffffff", { |msg| synth_core.setn(\mod_p6_Amts, msg.drop(1)) });
		this.addCommand("mod_audioInL", "ffffffffffff", { |msg| synth_core.setn(\mod_audioInL_Amts, msg.drop(1)) });
		this.addCommand("mod_audioInR", "ffffffffffff", { |msg| synth_core.setn(\mod_audioInR_Amts, msg.drop(1)) });

	}

	free { 
        if(osc_responder.notNil) { osc_responder.free };
        if(synth_core.notNil) { synth_core.free };
        if(synth_out.notNil) { synth_out.free };
        if(bufL.notNil) { bufL.free };
        if(bufR.notNil) { bufR.free };
        if(b_tape.notNil) { b_tape.free };
        if(b_mon.notNil) { b_mon.free };
        if(b_mod_vol.notNil) { b_mod_vol.free };
        if(b_mod_filt.notNil) { b_mod_filt.free };
        if(b_bleed.notNil) { b_bleed.free };
        if(norns_addr.notNil) { norns_addr.disconnect };
    }
}