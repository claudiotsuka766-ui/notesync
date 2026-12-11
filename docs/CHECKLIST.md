# Checklist: Firebase, instalação e teste (≈ 40 min)

## A. Firebase (console.firebase.google.com)
- [ ] Criar projeto `notesync` (Analytics desligado)
- [ ] Authentication › Método de login › **E-mail/senha** ativado
- [ ] Firestore › Criar banco › **modo de produção** › `southamerica-east1`
- [ ] Firestore › Regras › colar `firebase/firestore.rules` › **Publicar**
- [ ] Registrar app **Web** (`NoteSync Windows`, sem Hosting) › guardar o bloco `firebaseConfig`
- [ ] Registrar app **Android**, pacote exato `com.otsuka.notesync` › baixar `google-services.json`

Armadilhas: esquecer de **Publicar** as regras (o app dá erro de permissão); pacote Android com letra diferente.

## B. Instaladores (GitHub › Actions › última execução verde)
- [ ] Baixar artefato `NoteSync-Android` (APK) e `NoteSync-Windows` (EXE), ou pegar na página Releases
- [ ] Celular: permitir "instalar apps desconhecidos" e instalar o APK
- [ ] PC: executar o instalador (o SmartScreen pode avisar: "Mais informações › Executar assim mesmo")

## C. Conectar a nuvem
- [ ] **PC:** Conta e sincronização › Configurar a nuvem › colar o `firebaseConfig` › Salvar › reabrir
- [ ] PC: **Copiar configuração para outro aparelho** e enviar a si mesmo (e-mail/WhatsApp)
- [ ] **Celular:** colar o `google-services.json` (ou a configuração copiada) › Salvar › reabrir
- [ ] Celular: **Criar conta**; confirmar o e-mail pelo link
- [ ] PC: **Entrar** com o mesmo e-mail e senha
- [ ] Nos dois: ícone de nuvem com ✓ verde

## D. Roteiro de testes (`docs/TESTES.md`)
- [ ] 1 Nuvem com ✓ verde nos dois
- [ ] 2 Celular → PC (caderno "Teste", título e desenho)
- [ ] 3 PC → celular (edição com a página fechada no celular)
- [ ] 4–5 Modo avião: edição nos dois, reconectar → versão do PC + "cópia de conflito"
- [ ] 6 Senha no caderno (PC) → celular pede senha
- [ ] 7 Minimizar com caderno aberto → pede senha ao voltar
- [ ] 8 Exportar PDF igual à tela
- [ ] 9 "Desenhar só com caneta": palma não risca
- [ ] 10 Sair e usar "Esqueci minha senha" → e-mail chega

Se algo falhar: anote o número do passo, o aparelho e a mensagem exata na tela.
