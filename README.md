# NoteSync 1.2 — caderno digital e organizador de estudos para Android e Windows

Caderno com aparência de papel, escrita por teclado e por caneta/dedo, que funciona sem internet e sincroniza sozinho entre o celular e o PC.

## O que esta versão faz

| Recurso | Como funciona |
|---|---|
| Cadernos e páginas | Capas coloridas, páginas em formato A4 (pautado, quadriculado, pontilhado ou liso). |
| Texto + desenho na mesma página | Ferramentas Texto, Caneta, Marca-texto e Borracha; desfazer e refazer. |
| Caneta de verdade | Espessura pela pressão (canetas que informam pressão), botão/ponta de borracha da caneta e modo "só caneta" que ignora a palma da mão. |
| Offline primeiro | Tudo é salvo no aparelho a cada alteração (gravação atômica, com cópia de segurança). |
| Sincronização real | Em tempo real pelo Cloud Firestore. Alterações feitas sem internet sobem quando a conexão volta. |
| Conflitos sem perda | Se celular e PC editarem a mesma página ao mesmo tempo, as duas versões ficam guardadas; a do aparelho que chegou depois vira "cópia de conflito". |
| Conta | Cadastro, login, confirmação de e-mail e recuperação de senha (Firebase Authentication). |
| Senha por caderno | Conteúdo cifrado com AES-256-GCM (chave derivada da senha por PBKDF2-SHA256, 120 mil iterações). Nem o Firebase vê o texto. Bloqueia sozinho ao minimizar. |
| PDF fiel ao papel | Papel, texto e desenhos **em vetor** (nítidos em qualquer zoom). Texto longo ganha páginas de continuação. |
| Pastas | O usuário cria pastas (uma por disciplina, curso ou projeto) e guarda dentro delas cadernos, materiais e atividades. Cadernos podem ser movidos entre pastas pelo menu do caderno. |
| Materiais de aula | Anexe vídeos, PDFs, slides, documentos, imagens ou links (YouTube, Drive…). Toque para abrir no aplicativo padrão do aparelho. |
| Atividades e provas | Cadastre prazo e data/hora; marque atividades como feitas. |
| Avisos | Atividades atrasadas, de hoje ou dos próximos 3 dias e provas dos próximos 7 dias aparecem como avisos na tela inicial e no contador da aba **Agenda**. |
| Notificações (Android) | Lembretes na barra do celular, mesmo com o app fechado: atividade na véspera às 18h, no dia às 8h e 1 hora antes; prova uma semana antes às 9h, na véspera às 18h, no dia às 7h e 1 hora antes. Na primeira vez o Android pede permissão. Podem atrasar alguns minutos (economia de bateria). |
| Agenda | Visão única de todas as atividades e provas de todas as pastas, ordenadas por data. |
| Instaladores | APK para Android e instalador EXE para Windows, gerados automaticamente pelo GitHub. |

## Como obter os instaladores (sem instalar nada no PC)

O repositório já traz uma linha de produção (`.github/workflows/build.yml`) que, nos servidores gratuitos do GitHub, roda os testes, compila o APK e o programa do Windows e monta o instalador.

1. Crie uma conta em github.com e um repositório **privado** chamado `notesync`.
2. No PC, abra o repositório › **Add file › Upload files** e arraste **todo o conteúdo** desta pasta (inclusive a pasta `.github`). Confirme com **Commit changes**.
3. (Recomendado) Em **Settings › Secrets and variables › Actions**, cadastre a chave de assinatura Android (arquivo `LEIA-ME-CHAVE.txt` entregue à parte). Sem ela o APK funciona, mas cada versão nova exige desinstalar a anterior.
4. Abra a aba **Actions**: em cerca de 15 minutos aparecem os artefatos **NoteSync-Android** (APK) e **NoteSync-Windows** (instalador EXE).
5. Para publicar uma versão com link fixo: **Releases › Draft a new release**, crie a tag `v1.1.0` e publique. Os instaladores são anexados sozinhos.

> Windows: como o instalador não tem certificado pago de editor, o SmartScreen pode avisar. Clique em **Mais informações › Executar assim mesmo**.
> Android: permita "Instalar apps desconhecidos" para o navegador ou o gerenciador de arquivos.

## Ligar a nuvem

Siga `docs/GUIA-FIREBASE.md` (cerca de 10 minutos, plano gratuito, sem cartão). Há duas formas:

- **Colar no aplicativo:** Conta e sincronização › Configurar a nuvem › cole a configuração › reinicie. Não precisa recompilar.
- **Embutir no instalador:** cadastre os segredos `FIREBASE_CONFIG_ANDROID` e `FIREBASE_CONFIG_WINDOWS` no GitHub; os próximos instaladores já saem conectados.

> **Atualizando da versão 1.1:** republique as regras do Firestore (arquivo `firebase/firestore.rules`, console do Firebase › Firestore › Regras › Publicar). Elas passaram a aceitar as coleções `folders` e `items`; sem isso, pastas e atividades ficam só no aparelho e a sincronização mostra erro.

## Desenvolvimento local (opcional)

```bash
flutter pub get
flutter test                      # testes automáticos
bash tool/prepare_android.sh      # gera android/ com os ajustes
flutter run                       # celular conectado por USB
pwsh tool/prepare_windows.ps1     # no Windows, gera windows/
flutter run -d windows
```

## Estrutura

```
lib/
  core/      modelos, banco local, sincronização, senhas, estado do app
  cloud/     Firebase: configuração, login, Firestore
  export/    PDF e entrega do arquivo
  ui/        telas (cadernos, páginas, editor, conta, nuvem)
test/        testes (inclui dois aparelhos simulados sincronizando)
firebase/    regras de segurança do Firestore
installer/   script do instalador Windows (Inno Setup)
tool/        preparação das plataformas Android e Windows
docs/        guia do Firebase e roteiro de testes
```

## Limites conhecidos

- **Materiais não vão para a nuvem.** Vídeos e slides são grandes demais para o plano gratuito sem cartão. Pela nuvem sincronizam só pastas, nomes dos materiais, links, atividades e provas. O arquivo fica no aparelho em que foi anexado; em outro aparelho o app avisa e deixa anexar o arquivo de novo. No Android o arquivo é copiado para a pasta do app; no Windows ele é apenas referenciado (se for movido ou apagado, anexe de novo).
- **Notificações do sistema só no Android** (a partir do 7.0). No Windows os avisos ficam dentro do app (tela inicial e Agenda).
- Os lembretes são agendados no aparelho: uma atividade criada no PC só ganha lembrete no celular depois que o app abrir lá e sincronizar.

- Cada página aceita até ~900 KB na nuvem (limite do Firestore é 1 MiB por documento). Isso equivale a dezenas de milhares de pontos de caneta; o app avisa se passar.
- O PDF usa a fonte padrão Helvetica: acentos funcionam; emojis não aparecem.
- A cada abertura do app a lista de páginas é lida da nuvem; para uso pessoal fica muito abaixo da cota gratuita (50 mil leituras/dia).
- Esqueceu a senha de um caderno protegido? O conteúdo não pode ser recuperado — é o preço de a proteção ser real.
