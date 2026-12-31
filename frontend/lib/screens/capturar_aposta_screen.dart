import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../models/aposta.dart';
import '../models/bloco_ocr.dart';
import '../services/api_service.dart';
import '../services/ocr_service.dart';
import '../theme/app_theme.dart';
import '../widgets/carregando_animado.dart';
import 'revisar_apostas_ocr_screen.dart';

class CapturarApostaScreen extends StatefulWidget {
  final String casa;
  const CapturarApostaScreen({super.key, required this.casa});

  @override
  State<CapturarApostaScreen> createState() => _CapturarApostaScreenState();
}

class _CapturarApostaScreenState extends State<CapturarApostaScreen> {
  final _ocr = OcrService();
  final _api = ApiService();

  final List<XFile> _fila = [];
  int _totalNaFila = 0; // guarda o tamanho original pra mostrar "X de Y"
  bool _processando = false;
  String? _erro;
  int _salvas = 0;

  /// No celular usa o ML Kit local (offline). Na web, que não tem ML Kit,
  /// manda a imagem pro backend ler via Google Cloud Vision.
  Future<List<BlocoOCR>> _lerImagem(XFile imagem) {
    if (kIsWeb) return _api.lerImagemViaServidor(imagem);
    return _ocr.lerBlocos(imagem);
  }

  Future<void> _adicionarDaCamera() async {
    setState(() => _erro = null);
    final arquivo = await _ocr.escolherImagem(daCamera: true);
    if (arquivo == null) return; // usuário cancelou
    setState(() {
      _fila.add(arquivo);
      _totalNaFila = _fila.length;
    });
    if (!_processando) _processarFila();
  }

  Future<void> _adicionarDaGaleria() async {
    setState(() => _erro = null);
    final arquivos = await _ocr.escolherMultiplasImagens();
    if (arquivos.isEmpty) return; // usuário cancelou
    setState(() {
      _fila.addAll(arquivos);
      _totalNaFila = _fila.length;
    });
    if (!_processando) _processarFila();
  }

  /// Lê todas as prints da fila (cada uma pode ter várias apostas), junta
  /// tudo e abre UMA tela de revisão no fim — em vez de um formulário por
  /// print. A mesma aposta em duas prints da fila fica marcada uma vez só —
  /// e, se numa está em aberto e na outra já resolvida, vale a resolvida.
  Future<void> _processarFila() async {
    setState(() => _processando = true);

    final itens = <ItemRevisaoOcr>[];
    final vistas = <String, ItemRevisaoOcr>{}; // aposta -> item que ficou marcado
    var ignoradas = 0;
    var incompletas = 0;
    var falhas = 0;

    while (_fila.isNotEmpty) {
      final imagem = _fila.removeAt(0);
      setState(() {}); // atualiza o contador "X de Y" na tela

      try {
        final bytesImagem = await imagem.readAsBytes();
        final blocos = await _lerImagem(imagem);
        final resultado = await _api.analisarVarias(widget.casa, blocos);
        ignoradas += resultado.ignoradas;
        incompletas += resultado.incompletas;
        for (final r in resultado.apostas) {
          final item = RevisarApostasOcrScreen.itemDoRascunho(widget.casa, r, bytesImagem);
          // repetida entre prints DIFERENTES da mesma fila (o servidor só
          // compara dentro de uma print e com o que já está salvo)
          final s = r.rascunho;
          final chave = '${s.dataSugerida}|${s.odd}|${s.valorApostado}|${s.descricao}';
          final anterior = s.odd != null ? vistas[chave] : null;
          if (anterior == null) {
            if (s.odd != null) vistas[chave] = item;
          } else if (anterior.aposta?.resultado == ResultadoAposta.aberto &&
              item.aposta != null &&
              item.aposta!.resultado != ResultadoAposta.aberto) {
            anterior.selecionada = false; // a desta print já mostra o resultado
            vistas[chave] = item;
          } else {
            item.selecionada = false;
          }
          itens.add(item);
        }
      } catch (e) {
        falhas++;
        if (mounted) setState(() => _erro = 'Não consegui processar uma das imagens: $e');
      }
    }

    _totalNaFila = 0;
    if (!mounted) return;
    setState(() => _processando = false);
    if (itens.isEmpty && falhas > 0) return; // só deu erro: deixa a mensagem na tela

    final salvou = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RevisarApostasOcrScreen(
          casa: widget.casa,
          itens: itens,
          ignoradas: ignoradas,
          incompletas: incompletas,
        ),
      ),
    );
    if (salvou == true) _salvas++;

    // avisa a tela anterior pra recarregar
    if (_salvas > 0 && mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  void dispose() {
    _ocr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final naFila = _fila.length;
    final posicaoAtual = _totalNaFila - naFila; // já processadas + a atual

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _processando && _totalNaFila > 1
              ? 'Print ${posicaoAtual.clamp(1, _totalNaFila)} de $_totalNaFila — ${widget.casa}'
              : 'Print da ${widget.casa}',
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            if (kIsWeb)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppColors.destaque.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Na versão web, a leitura da imagem acontece no servidor (pode levar alguns segundos a mais que no celular).',
                  style: TextStyle(fontSize: 12, color: AppColors.textoSecundario),
                ),
              ),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.superficie,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.borda),
                ),
                clipBehavior: Clip.antiAlias,
                child: _processando
                    ? const CarregandoAnimado(mensagem: 'Lendo a imagem...')
                    : const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Tire uma foto do print da aposta,\nou escolha uma ou várias da galeria',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textoSecundario),
                          ),
                        ),
                      ),
              ),
            ),
            if (_erro != null) ...[
              const SizedBox(height: 12),
              Text(_erro!, style: const TextStyle(color: AppColors.red), textAlign: TextAlign.center),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (!kIsWeb)
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _processando ? null : _adicionarDaCamera,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Câmera'),
                    ),
                  ),
                if (!kIsWeb) const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _processando ? null : _adicionarDaGaleria,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(kIsWeb ? 'Escolher imagens' : 'Galeria (várias)'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
