-- =============================================================
-- DESAFIO DA NOITE — SQL MURDER MYSTERY
-- Banco de Dados II
-- Jogo: https://mystery.knightlab.com/  (banco SQLite)
-- =============================================================
-- Dados iniciais da investigação:
--   Data do crime: 15/01/2018 (no banco: 20180115)
--   Cidade: SQL City
--   Ocorrência: murder (assassinato)
--
-- Tabelas do banco:
--   crime_scene_report     relatórios policiais
--   person                 cadastro de pessoas (endereço, CNH, SSN)
--   interview              depoimentos (person_id -> person.id)
--   drivers_license        CNH: aparência física e veículo
--   get_fit_now_member     sócios da academia Get Fit Now
--   get_fit_now_check_in   entradas/saídas na academia
--   facebook_event_checkin presença em eventos
--   income                 renda anual (ssn -> person.ssn)
--   solution               verificação da resposta do jogo
-- =============================================================


-- =============================================================
-- PARTE 1 E 2 — INVESTIGAÇÃO E EVIDÊNCIAS
-- =============================================================

-- -------------------------------------------------------------
-- CONSULTA 0 — Conhecer a estrutura do banco
-- Objetivo: ver quais tabelas existem e suas colunas antes de
-- começar a investigação.
-- -------------------------------------------------------------
SELECT name, sql
FROM sqlite_master
WHERE type = 'table';


-- -------------------------------------------------------------
-- CONSULTA 1 — Recuperar o relatório do crime
-- Objetivo: encontrar o relatório perdido filtrando por data,
-- tipo de ocorrência e cidade (WHERE + AND).
-- -------------------------------------------------------------
SELECT *
FROM crime_scene_report
WHERE date = 20180115
  AND type = 'murder'
  AND city = 'SQL City';

-- EVIDÊNCIA: as câmeras mostram DUAS testemunhas:
--   1ª) mora na ÚLTIMA casa da rua "Northwestern Dr";
--   2ª) se chama Annabel e mora na rua "Franklin Ave".
-- CONTRIBUIÇÃO: o caso passa a depender de encontrar e ouvir
-- essas duas testemunhas.


-- -------------------------------------------------------------
-- CONSULTA 2 — Identificar a 1ª testemunha
-- Objetivo: "última casa" = maior número da rua. Ordenamos de
-- forma decrescente e pegamos só o primeiro (ORDER BY + LIMIT).
-- -------------------------------------------------------------
SELECT *
FROM person
WHERE address_street_name = 'Northwestern Dr'
ORDER BY address_number DESC
LIMIT 1;

-- EVIDÊNCIA: Morty Schapiro (id 14887), número 4919.


-- -------------------------------------------------------------
-- CONSULTA 3 — Identificar a 2ª testemunha
-- Objetivo: localizar Annabel na Franklin Ave usando LIKE,
-- pois só conhecemos o primeiro nome.
-- -------------------------------------------------------------
SELECT *
FROM person
WHERE address_street_name = 'Franklin Ave'
  AND name LIKE 'Annabel%';

-- EVIDÊNCIA: Annabel Miller (id 16371).


-- -------------------------------------------------------------
-- CONSULTA 4 — Ler os depoimentos das duas testemunhas
-- Objetivo: relacionar person com interview (INNER JOIN por
-- person_id) para obter o nome junto com o depoimento.
-- -------------------------------------------------------------
SELECT p.id, p.name, i.transcript
FROM interview i
INNER JOIN person p ON p.id = i.person_id
WHERE p.id IN (14887, 16371);

-- EVIDÊNCIAS (resumo dos depoimentos):
--   Morty Schapiro: ouviu um tiro e viu um HOMEM fugir com uma
--     bolsa da academia "Get Fit Now Gym". O número de sócio na
--     bolsa começava com "48Z" e só sócios GOLD têm essa bolsa.
--     O homem fugiu em um carro cuja placa contém "H42W".
--   Annabel Miller: viu o crime e reconheceu o assassino da
--     academia, onde treinava no dia 9 de janeiro (20180109).
-- CONTRIBUIÇÃO: agora temos 5 filtros sobre o suspeito: homem,
-- sócio gold, id começando com 48Z, placa com H42W e presença
-- na academia em 09/01/2018.


-- -------------------------------------------------------------
-- CONSULTA 5 — Confirmar o horário de Annabel na academia
-- Objetivo: saber em que horário ela estava lá para cruzar com
-- os outros sócios (JOIN member x check_in).
-- -------------------------------------------------------------
SELECT m.id, m.name, c.check_in_date, c.check_in_time, c.check_out_time
FROM get_fit_now_member m
INNER JOIN get_fit_now_check_in c ON c.membership_id = m.id
WHERE m.person_id = 16371
  AND c.check_in_date = 20180109;

-- EVIDÊNCIA: Annabel esteve na academia das 16:00 às 17:00.


-- -------------------------------------------------------------
-- CONSULTA 6 — Sócios "48Z" que estavam na academia em 09/01
-- Objetivo: aplicar as pistas de Morty (48Z + gold) e de
-- Annabel (data 09/01/2018) juntas.
-- -------------------------------------------------------------
SELECT m.id, m.person_id, m.name, m.membership_status,
       c.check_in_date, c.check_in_time, c.check_out_time
FROM get_fit_now_member m
INNER JOIN get_fit_now_check_in c ON c.membership_id = m.id
WHERE c.check_in_date = 20180109
  AND m.id LIKE '48Z%'
  AND m.membership_status = 'gold';

-- EVIDÊNCIA: restam DOIS suspeitos, ambos gold e presentes no
-- mesmo horário de Annabel:
--   48Z7A Joe Germuska  (16:00 às 17:30)
--   48Z55 Jeremy Bowers (15:30 às 17:00)
-- CONTRIBUIÇÃO: a pista da placa vai desempatar.


-- -------------------------------------------------------------
-- CONSULTA 7 — Cruzar com a placa do carro (prova principal)
-- Objetivo: juntar 4 tabelas (person, drivers_license,
-- get_fit_now_member, get_fit_now_check_in) e aplicar TODAS as
-- pistas ao mesmo tempo.
-- -------------------------------------------------------------
SELECT p.id, p.name, m.id AS membership_id, m.membership_status,
       dl.gender, dl.plate_number, dl.car_make, dl.car_model
FROM person p
INNER JOIN get_fit_now_member m   ON m.person_id = p.id
INNER JOIN get_fit_now_check_in c ON c.membership_id = m.id
INNER JOIN drivers_license dl     ON dl.id = p.license_id
WHERE m.id LIKE '48Z%'
  AND m.membership_status = 'gold'
  AND c.check_in_date = 20180109
  AND dl.plate_number LIKE '%H42W%'
  AND dl.gender = 'male';

-- EVIDÊNCIA: apenas Jeremy Bowers (id 67318) atende a todas as
-- pistas: homem, sócio gold 48Z55, estava na academia em 09/01
-- e tem um Chevrolet Spark LS de placa 0H42W2.


-- -------------------------------------------------------------
-- CONSULTA 7.1 — Por que Joe Germuska foi descartado?
-- Objetivo: usar LEFT JOIN para ver os dois suspeitos mesmo que
-- um deles não tenha CNH cadastrada.
-- -------------------------------------------------------------
SELECT p.id, p.name, p.license_id, dl.plate_number, dl.car_make
FROM person p
LEFT JOIN drivers_license dl ON dl.id = p.license_id
WHERE p.id IN (28819, 67318);

-- EVIDÊNCIA: o license_id de Joe Germuska (173289) não tem
-- registro em drivers_license (colunas NULL no LEFT JOIN), então
-- não existe carro dele com placa "H42W". Só Jeremy Bowers fecha
-- todas as pistas.


-- -------------------------------------------------------------
-- CONSULTA 8 — Mesma conclusão usando SUBCONSULTAS
-- Objetivo: mostrar que a resposta não depende de um único
-- caminho: o id da pessoa vem de consultas internas.
-- -------------------------------------------------------------
SELECT id, name
FROM person
WHERE id IN (
        SELECT person_id
        FROM get_fit_now_member
        WHERE id LIKE '48Z%'
          AND membership_status = 'gold'
          AND id IN (SELECT membership_id
                     FROM get_fit_now_check_in
                     WHERE check_in_date = 20180109)
      )
  AND license_id IN (
        SELECT id
        FROM drivers_license
        WHERE plate_number LIKE '%H42W%'
      );

-- EVIDÊNCIA: o resultado é novamente Jeremy Bowers.


-- -------------------------------------------------------------
-- CONSULTA 9 — Verificar a resposta no próprio jogo
-- -------------------------------------------------------------
INSERT INTO solution VALUES (1, 'Jeremy Bowers');
SELECT value FROM solution;

-- RESULTADO: o jogo confirma que Jeremy Bowers é o assassino e
-- propõe um desafio extra: ler o depoimento dele para descobrir
-- quem está por trás do crime.


-- =============================================================
-- MISTÉRIO ADICIONAL — QUEM CONTRATOU O ASSASSINO?
-- =============================================================

-- -------------------------------------------------------------
-- CONSULTA 10 — Depoimento do assassino
-- -------------------------------------------------------------
SELECT p.name, i.transcript
FROM interview i
INNER JOIN person p ON p.id = i.person_id
WHERE p.name = 'Jeremy Bowers';

-- EVIDÊNCIA (resumo): Jeremy foi contratado por uma MULHER rica.
-- Ela tem entre 65 e 67 polegadas de altura, cabelo RUIVO,
-- dirige um TESLA MODEL S e foi ao "SQL Symphony Concert"
-- 3 vezes em dezembro de 2017.


-- -------------------------------------------------------------
-- CONSULTA 11 — Encontrar a mandante
-- Objetivo: cruzar aparência e carro (drivers_license), presença
-- nos concertos (facebook_event_checkin) e renda (income).
-- GROUP BY + HAVING garante exatamente 3 idas em dezembro.
-- LEFT JOIN em income para não perder ninguém sem renda cadastrada.
-- -------------------------------------------------------------
SELECT p.id, p.name,
       dl.height, dl.hair_color, dl.car_make, dl.car_model,
       inc.annual_income,
       COUNT(*) AS idas_ao_concerto
FROM person p
INNER JOIN drivers_license dl       ON dl.id = p.license_id
INNER JOIN facebook_event_checkin f ON f.person_id = p.id
LEFT JOIN income inc                ON inc.ssn = p.ssn
WHERE dl.gender = 'female'
  AND dl.hair_color = 'red'
  AND dl.height BETWEEN 65 AND 67
  AND dl.car_make = 'Tesla'
  AND dl.car_model = 'Model S'
  AND f.event_name = 'SQL Symphony Concert'
  AND f.date BETWEEN 20171201 AND 20171231
GROUP BY p.id, p.name
HAVING COUNT(*) = 3;

-- EVIDÊNCIA: Miranda Priestly (id 99716): mulher, ruiva, 66
-- polegadas, Tesla Model S, foi 3 vezes ao concerto em dezembro
-- de 2017 e tem renda anual de US$ 310.000 ("muito dinheiro").


-- -------------------------------------------------------------
-- CONSULTA 12 — Verificar a mandante no jogo
-- -------------------------------------------------------------
INSERT INTO solution VALUES (1, 'Miranda Priestly');
SELECT value FROM solution;

-- RESULTADO: o jogo confirma que Miranda Priestly é a mandante.


/* =============================================================
   PARTE 3 — CONCLUSÃO
   =============================================================

1) Quem foi o responsável pelo assassinato?
   O executor foi JEREMY BOWERS (person_id 67318). A mandante
   do crime foi MIRANDA PRIESTLY (person_id 99716), que o
   contratou. As duas respostas foram confirmadas pela tabela
   solution do próprio jogo.

2) Quais foram as principais evidências encontradas?
   - Relatório de 15/01/2018: duas testemunhas (última casa da
     Northwestern Dr e Annabel, da Franklin Ave).
   - Morty Schapiro: homem com bolsa da Get Fit Now, número de
     sócio iniciando em "48Z" (só gold) e placa com "H42W".
   - Annabel Miller: reconheceu o assassino da academia no dia
     09/01/2018.
   - Jeremy Bowers é o único sócio gold "48Z" presente na
     academia em 09/01 que tem placa com "H42W" (0H42W2).
   - Depoimento de Jeremy: mulher rica, ruiva, 65"-67", Tesla
     Model S, 3 idas ao SQL Symphony Concert em dez/2017.
   - Miranda Priestly é a única que atende a todas essas
     características, com renda anual de US$ 310.000.

3) Quais tabelas foram fundamentais para solucionar o caso?
   crime_scene_report (ponto de partida), person (identificar
   pessoas), interview (depoimentos), get_fit_now_member e
   get_fit_now_check_in (sócio 48Z e presença em 09/01),
   drivers_license (placa, sexo e aparência),
   facebook_event_checkin (idas ao concerto) e income (renda).

4) Como os relacionamentos entre tabelas contribuíram para a
   investigação?
   Cada tabela guardava só uma parte da história, e as chaves
   permitiram ligar essas partes: person.id liga a pessoa ao
   depoimento (interview.person_id), à academia
   (get_fit_now_member.person_id) e aos eventos
   (facebook_event_checkin.person_id); person.license_id liga à
   CNH (drivers_license.id); person.ssn liga à renda
   (income.ssn); e get_fit_now_member.id liga ao check-in
   (get_fit_now_check_in.membership_id). Com INNER JOIN foi
   possível aplicar todas as pistas ao mesmo tempo e reduzir os
   suspeitos a uma única pessoa; o LEFT JOIN em income evitou
   descartar suspeitas sem renda cadastrada, e as subconsultas
   confirmaram o mesmo resultado por outro caminho.
============================================================= */
