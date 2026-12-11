# Testes do NoteSync

## Automáticos (rodam no GitHub a cada envio)

`flutter test` executa:

**Sincronização — dois aparelhos simulados (`test/sync_test.dart`)**
- Página criada no celular aparece no PC, sem gerar cópia pelo eco do próprio envio.
- Edição no PC volta para o celular.
- Edição simultânea com o celular offline: as duas versões são preservadas nos dois aparelhos.
- Conflito detectado no momento do envio (notificação atrasada da nuvem).
- Apagar num aparelho e editar no outro: a edição vence e a página volta.
- Exclusão se propaga.
- Senha definida offline não se perde com renomeação feita no outro aparelho.
- Sem internet: guarda, marca como pendente e envia quando a conexão volta.
- Dados locais sobrevivem a fechar e reabrir o app.

**Núcleo (`test/core_test.dart`, `test/app_state_test.dart`)**
- Codificação compacta dos traços e ida-e-volta da página em JSON.
- Senha certa abre, errada não; conteúdo adulterado é rejeitado.
- Caderno protegido não guarda texto puro no disco nem na nuvem; troca e remoção de senha.
- Edição vinda de outro aparelho durante a edição local vira cópia, sem perda.
- Cadernos criados sem conta migram para a conta.
- Leitura da configuração do Firebase (trecho Web, google-services.json, exportação).
- PDF com desenhos por pressão, marca-texto, ponto isolado e texto longo.
- Tela inicial: criar um caderno pela interface; criar uma pasta, ver suas três abas e a Agenda.

**Pastas, materiais e avisos (`test/study_test.dart`)**
- Tipo do material pela extensão (vídeo, PDF, slides, documento, imagem).
- Regras dos avisos: atrasada, hoje, próximos dias; prova até 7 dias antes; concluídas e materiais não avisam.
- Pasta com caderno, material, atividade e prova; excluir a pasta não apaga os cadernos.
- Pastas e atividades sincronizam entre dois aparelhos sem duplicar, mesmo com edição simultânea.

**Lembretes do Android (`test/reminders_test.dart`)**
- Atividade: véspera às 18h, no dia às 8h e 1 hora antes; prova: uma semana antes, véspera, no dia e 1 hora antes.
- Prazo cedo pula o lembrete da manhã; nada no passado nem depois do prazo.
- Concluídas, vencidas, sem data e materiais não geram lembrete; limite de lembretes agendados.

## Roteiro manual (celular + PC, ~15 minutos)

| # | Passo | Esperado |
|---|---|---|
| 1 | Instale nos dois aparelhos, configure a nuvem e entre na mesma conta | Ícone de nuvem com ✓ verde |
| 2 | No celular, crie o caderno "Teste", escreva um título e desenhe | Em segundos aparece no PC |
| 3 | No PC, edite o texto da mesma página com ela fechada no celular | Celular mostra a versão nova |
| 4 | Ative o modo avião no celular, edite a página; no PC edite a mesma página | — |
| 5 | Desative o modo avião | Os dois ficam com a página do PC e uma "cópia de conflito" com o texto do celular |
| 6 | Proteja o caderno com senha no PC | No celular, o caderno pede a senha |
| 7 | Minimize o app com o caderno aberto | Ao voltar, pede a senha de novo |
| 8 | Exporte o caderno em PDF | Papel, texto e desenhos iguais à tela |
| 9 | Com caneta: ative "Desenhar só com caneta" e apoie a mão na tela | A palma não risca |
| 10 | Saia da conta e use "Esqueci minha senha" | E-mail de redefinição chega |
| 11 | No celular, crie uma atividade com prazo daqui a 1h05 e permita as notificações | Em ~5 minutos chega "Atividade vence em 1 hora", mesmo com o app fechado |
