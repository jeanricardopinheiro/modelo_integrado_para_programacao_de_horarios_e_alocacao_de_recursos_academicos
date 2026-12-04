# pre_process.jl
#
# Gera os conjuntos e matrizes derivados dos dados de entrada (usados pelo Solver 3).
#
# CONVENÇÃO: todos os ids (u, p, g, s, d, h, t, l) são inteiros 1..N consecutivos,
# porque o próprio id é usado como posição em vetores/matrizes (Hu[u], Aup[u,p], ...).
# `validarDados` confere isso.
#
# Este arquivo deve ser incluído UMA vez (em entrada.jl). Os solvers não precisam
# dele: recebem tudo pronto dentro da struct ParametrosSolver3.

# ---------------------------------------------------------------------------
# R_u : padrões de blocos de cada UC
# ---------------------------------------------------------------------------

# Padrões r = (b_1, ..., b_m) com  sum(b_i) == n,  1 <= b_i <= bmax  e  m <= max_partes.
#
#   ordenados = true (padrão): SEQUÊNCIAS, como na definição de R_u e na sua função `gerar`
#       (b = 1, 2, ..., min(bmax, restante) em cada posição).  n=4 -> 8 padrões.
#   ordenados = false: só partições (ordem não crescente).    n=4 -> 5 padrões.
function gerarPadroes(n::Int, bmax::Int, max_partes::Int; ordenados::Bool = true)
    padroes = Vector{Vector{Int}}()
    corrente = Int[]

    function rec(restante, maior)
        if restante == 0
            push!(padroes, copy(corrente))
            return
        end
        length(corrente) == max_partes && return   # poda: não cabem mais blocos
        for b in (ordenados ? (1:min(bmax, restante)) : (min(maior, restante):-1:1))
            push!(corrente, b)
            rec(restante - b, ordenados ? bmax : b)
            pop!(corrente)
        end
    end

    rec(n, bmax)
    return padroes
end

# Ru[u] = lista de padrões da UC u.
# Limites aplicados (nenhum deles exclui horário que o modelo aceitaria):
#   - b_i <= bmax (parâmetro) e b_i <= tamanho do turno da UC: um bloco maior não tem
#     início possível em J, então R32 zeraria q[u,r] de qualquer jeito;
#   - m_ur <= |D|: R33 permite no máximo um bloco por dia.
function gerarRu(Hu, D, Hdt, tu; bmax = 4, ordenados = true)
    Ru = Vector{Vector{Vector{Int}}}(undef, length(Hu))
    for u in eachindex(Hu)
        maior_turno = maximum(length(Hdt[d, tu[u]]) for d in D)
        limite = min(bmax, maior_turno)
        Ru[u] = gerarPadroes(Hu[u], limite, length(D); ordenados = ordenados)
        isempty(Ru[u]) && error("UC $u: nenhum padrão possível (Hu = $(Hu[u]), blocos de até $limite, no máximo $(length(D)) blocos)")

    end
    conferirRu(Ru, Hu, D, Hdt, tu; bmax = bmax)
    return Ru
end

# Confere a definição de R_u para qualquer Ru (gerado ou informado pelo usuário):
#   sum_i b_iur == Hu[u],  b_iur >= 1,  m_ur <= |D|,  e cada bloco cabe no turno da UC.
function conferirRu(Ru, Hu, D, Hdt, tu; bmax = typemax(Int))
    length(Ru) == length(Hu) ||
        error("Ru tem $(length(Ru)) UCs, mas Hu tem $(length(Hu)).")
    for u in eachindex(Hu)
        isempty(Ru[u]) && error("UC $u: Ru[$u] está vazio.")
        maior_turno = maximum(length(Hdt[d, tu[u]]) for d in D)
        limite = min(bmax, maior_turno)
        for r in Ru[u]
            sum(r) == Hu[u] || error("UC $u: padrão $r soma $(sum(r)), mas Hu = $(Hu[u]).")
            all(b -> 1 <= b <= limite, r) ||
                error("UC $u: padrão $r tem bloco fora de 1..$limite (turno comporta $maior_turno).")
            length(r) <= length(D) ||
                error("UC $u: padrão $r tem mais blocos que dias ($(length(D))); R33 permite um bloco por dia.")
        end
    end
    return true
end

# ---------------------------------------------------------------------------
# turno de cada UC
# ---------------------------------------------------------------------------

# tu[u] = turno t tal que u ∈ Ut[t]
function gerarTu(Ut, U, T)
    tu = zeros(Int, length(U))
    for t in T, u in Ut[t]
        tu[u] != 0 && error("UC $u aparece em mais de um turno de Ut")
        tu[u] = t
    end
    sem_turno = findall(==(0), tu)
    isempty(sem_turno) || error("UCs sem turno em Ut: $sem_turno")
    return tu
end

# ---------------------------------------------------------------------------
# J_{i,u,r,d} : horários em que o bloco i do padrão r da UC u pode COMEÇAR no dia d
# ---------------------------------------------------------------------------

# Os b horários consecutivos h, h+1, ..., h+b-1 do bloco precisam estar TODOS dentro do
# turno da UC naquele dia (não assume que o turno é uma faixa contínua de ids).
# Chave: (i, u, r, d)  ->  vetor de horários iniciais h.
function gerarJ(Ru, U, D, Hdt, tu)
    J = Dict{NTuple{4,Int},Vector{Int}}()
    for u in U, r in eachindex(Ru[u]), i in eachindex(Ru[u][r]), d in D
        b = Ru[u][r][i]
        turno = Hdt[d, tu[u]]
        J[(i, u, r, d)] = [h for h in turno if all(k -> k in turno, h:(h + b - 1))]
    end
    return J
end

# ---------------------------------------------------------------------------
# W_{j,d,h,i,u,r} : o bloco i (padrão r, UC u) iniciado em h no dia d ocupa o horário j?
# ---------------------------------------------------------------------------

# O array 6D denso seria quase todo zero. Guardo só os j com W = 1:
#   W[(i,u,r,d,h)] = h:(h+b-1)      (b = tamanho do bloco i do padrão r)
# Equivale a w[j,d,h,i,u,r] = 1  <=>  j in W[(i,u,r,d,h)]
function gerarW(Ru, J)
    W = Dict{NTuple{5,Int},UnitRange{Int}}()
    for ((i, u, r, d), inicios) in J
        b = Ru[u][r][i]
        for h in inicios
            W[(i, u, r, d, h)] = h:(h + b - 1)
        end
    end
    return W
end

# Inverso de W, para montar R34 sem varrer tudo:
#   Cobre[(u,j)] = [(i,r,d,h), ...]  = blocos que, se ativados, ocupam o horário j da UC u
function gerarCobre(W)
    Cobre = Dict{Tuple{Int,Int},Vector{NTuple{4,Int}}}()
    for ((i, u, r, d, h), slots) in W
        for j in slots
            push!(get!(Cobre, (u, j), NTuple{4,Int}[]), (i, r, d, h))
        end
    end
    return Cobre
end

# ---------------------------------------------------------------------------
# C_us : sala s é compatível com a UC u?
# ---------------------------------------------------------------------------

# C_us = 1 se a sala s é compatível com a UC u, isto é, s ∈ Su[u].
# Segue o documento: a capacidade NÃO entra aqui, é tratada pela R3.14 (x = 0 se Q_s <= V_u).
# Se preferir a alternativa R3.15 (C_us = 0 quando Q_s <= V_u), use capacidade = true.
function gerarCus(Su, Qs, Vu, U, S; capacidade = false)
    Cus = zeros(Int, length(U), length(S))
    for u in U, s in Su[u]
        if !capacidade || Qs[s] > Vu[u]
            Cus[u, s] = 1
        end
    end
    return Cus
end

# ---------------------------------------------------------------------------
# Tipos de sala (L, S_l) e B_ul
# ---------------------------------------------------------------------------

# tipos[s] = "SALA" / "LAB" / ... (na ordem dos códigos das salas)
function gerarSl(tipos)
    nomes = unique(tipos)
    L = collect(1:length(nomes))
    Sl = [findall(==(nome), tipos) for nome in nomes]
    return L, Sl, nomes
end

# B_ul = 1 se a UC u EXIGE uma sala do tipo l simultaneamente (R3.16: soma_{s∈S_l} x = B_ul*y).
# Os dados não trazem esse parâmetro. Aqui ele é DERIVADO de Su: Bul = 1 se alguma sala de Su
# é do tipo l. Isso só está certo se Su significar "tipos que a UC usa juntos". Se Su for uma
# lista de ALTERNATIVAS (a UC usa uma dessas salas), Bul precisa vir de outra fonte.
# Nos seus dados, as UCs 13, 15, 17, 18, 19, 20, 21, 26 e 27 têm SALA e LAB em Su,
# logo ficam exigindo uma sala e um laboratório ao mesmo tempo.
function gerarBul(Su, Sl, U, L)
    Bul = zeros(Int, length(U), length(L))
    for u in U, l in L
        if !isempty(intersect(Su[u], Sl[l]))
            Bul[u, l] = 1
        end
    end
    return Bul
end

# ---------------------------------------------------------------------------
# I_r : pares de horários que violam o descanso mínimo entre jornadas
# ---------------------------------------------------------------------------

# Entre o dia d e o dia d+1, com hld[d] = último horário do dia d e hfd1[d] = primeiro do dia d+1
# (os mesmos três pares das restrições R_6, R_7 e R_8 do seu Solver 1):
#   (último, primeiro)   (penúltimo, primeiro)   (último, segundo)
function gerarIr(hld, hfd1, D)
    Ir = Tuple{Int,Int}[]
    for d in D[1:end-1]
        push!(Ir, (hld[d],     hfd1[d]))
        push!(Ir, (hld[d] - 1, hfd1[d]))
        push!(Ir, (hld[d],     hfd1[d] + 1))
    end
    return Ir
end

# ---------------------------------------------------------------------------
# A_up e A_ug
# ---------------------------------------------------------------------------

# Aup[u,p] = 1 se o professor p leciona a UC u (índice [u,p], não [u][p])
function gerarAup(Up, U, P)
    Aup = zeros(Int, length(U), length(P))
    for p in P, u in Up[p]
        Aup[u, p] = 1
    end
    return Aup
end

# Aug[u,g] = 1 se a UC u pertence à turma g
function gerarAug(Ug, U, G)
    Aug = zeros(Int, length(U), length(G))
    for g in G, u in Ug[g]
        Aug[u, g] = 1
    end
    return Aug
end

# ---------------------------------------------------------------------------
# Tamanhos da planilha (erro imediato, listando tudo que não bate)
# ---------------------------------------------------------------------------

function validarEstrutura(v)
    erros = String[]
    nU, nP, nG, nS = length(v["u"]), length(v["p"]), length(v["g"]), length(v["s"])
    nT, nD = length(v["t"]), length(v["d"])

    esperado = [
        ("hu",   length(v["hu"]),   nU), ("vu", length(v["vu"]), nU), ("su", length(v["su"]), nU),
        ("up",   length(v["up"]),   nP), ("ug", length(v["ug"]), nG),
        ("qs",   length(v["qs"]),   nS), ("nt", length(v["nt"]), nT),
        ("ut",   length(v["ut"]),   nT), ("hd", length(v["hd"]), nD),
        ("hdt",  size(v["hdt"], 1), nD), ("hdt (turnos)", size(v["hdt"], 2), nT),
    ]
    haskey(v, "hld")  && push!(esperado, ("hld",  length(v["hld"]),  nD))
    haskey(v, "hfd1") && push!(esperado, ("hfd1", length(v["hfd1"]), nD - 1))
    haskey(v, "gt")   && push!(esperado, ("gt",   length(v["gt"]),   nG))
    if haskey(v, "l") && haskey(v, "sl")
        push!(esperado, ("sl", length(v["sl"]), length(v["l"])))
    end
    if haskey(v, "tu")   # tu pode vir como vetor por UC ou como conjuntos por turno (igual a ut)
        push!(esperado, v["tu"] isa Vector{Vector{Int}} ? ("tu (por turno)", length(v["tu"]), nT) :
                                                          ("tu (por UC)",    length(v["tu"]), nU))
    end

    for (nome, tem, deve) in esperado
        tem == deve || push!(erros, "'$nome' tem $tem elementos, mas o esperado é $deve.")
    end

    isempty(erros) || error("A planilha de entrada não fecha:\n  - " * join(erros, "\n  - "))
    return true
end

# ---------------------------------------------------------------------------
# Validação dos dados de entrada (devolve uma lista de avisos)
# ---------------------------------------------------------------------------

function validarDados(v)
    avisos = String[]
    U, G, T, D = v["u"], v["g"], v["t"], v["d"]

    for nome in ("u", "p", "g", "s", "d", "t", "h")
        conj = v[nome]
        conj == collect(1:length(conj)) ||
            push!(avisos, "O conjunto '$nome' não é 1..N consecutivo; o código usa o id como posição.")
    end

    # cada UC precisa estar em exatamente um turno de Ut
    contagem = zeros(Int, length(U))
    for t in T, u in v["ut"][t]
        contagem[u] += 1
    end
    for u in U
        contagem[u] == 1 || push!(avisos, "UC $u aparece $(contagem[u]) vez(es) em Ut (deveria ser 1).")
    end

    # Ut x Gt: o turno da UC deve ser o turno da sua turma
    if haskey(v, "gt")
        for g in G, u in v["ug"][g]
            t = v["gt"][g][1]
            u in v["ut"][t] ||
                push!(avisos, "UC $u é da turma $g (turno $t) mas NÃO está em Ut[$t].")
        end

        # carga horária da turma x horários disponíveis no turno dela
        for g in G
            t = v["gt"][g][1]
            disponiveis = sum(length(v["hdt"][d, t]) for d in D)
            pedidas = sum(v["hu"][u] for u in v["ug"][g])
            pedidas > disponiveis &&
                push!(avisos, "Turma $g: soma de Hu = $pedidas, mas o turno $t só tem $disponiveis horários na semana (inviável).")
        end
    end

    # Hdt[d,t] deve repartir exatamente os horários de Hd[d]
    for d in D
        uniao = sort(reduce(vcat, [v["hdt"][d, t] for t in T]))
        uniao == sort(v["hd"][d]) ||
            push!(avisos, "Dia $d: a união de Hdt[$d,t] não é igual a Hd[$d].")
    end

    # professor, sala e capacidade
    com_professor = reduce(vcat, v["up"])
    for u in U
        u in com_professor || push!(avisos, "UC $u não tem professor em Up.")
        if isempty(v["su"][u])
            push!(avisos, "UC $u não tem nenhuma sala em Su.")
        elseif all(v["qs"][s] < v["vu"][u] for s in v["su"][u])
            push!(avisos, "UC $u: nenhuma sala de Su comporta Vu[$u] = $(v["vu"][u]).")
        end
    end

    return avisos
end

# ---------------------------------------------------------------------------
# Pipeline: dados lidos -> tudo que o Solver 3 precisa
# ---------------------------------------------------------------------------

# v         : Dict com os dados lidos do CSV (chaves em minúsculas)
# bmax      : tamanho máximo de um bloco de aulas seguidas (usado só se a planilha não tiver 'ru')
# ordenados : true = sequências (padrão, como em R_u); false = partições
#
# Vêm da planilha: l, sl (tipos de sala), tu (turno das UCs), hld, hfd1.
# São calculados aqui: Ru (se não houver linha 'ru'), J, W, Cus, Bul, Ir, Aup, Aug.
function preprocessar(v; bmax = 4, ordenados = true)
    U, P, G, S, D, T = v["u"], v["p"], v["g"], v["s"], v["d"], v["t"]

    # t_u: pode vir como vetor por UC ("vector") ou como conjuntos por turno ("vector_in_vector",
    # o mesmo formato de ut). Sem a linha 'tu', usa ut.
    tu_ut = gerarTu(v["ut"], U, T)
    if haskey(v, "tu")
        tu = v["tu"] isa Vector{Vector{Int}} ? gerarTu(v["tu"], U, T) : v["tu"]
        tu == tu_ut || @warn "A linha 'tu' da planilha não coincide com 'ut'; usando 'tu'."
    else
        tu = tu_ut
    end

    if haskey(v, "ru")
        # o usuário informa os padrões de cada UC
        Ru = v["ru"]
        conferirRu(Ru, v["hu"], D, v["hdt"], tu)
    else
        Ru = gerarRu(v["hu"], D, v["hdt"], tu; bmax = bmax, ordenados = ordenados)
    end

    J     = gerarJ(Ru, U, D, v["hdt"], tu)
    W     = gerarW(Ru, J)
    Cobre = gerarCobre(W)
    Cus   = gerarCus(v["su"], v["qs"], v["vu"], U, S)

    L, Sl = v["l"], v["sl"]
    Bul   = gerarBul(v["su"], Sl, U, L)

    for u in U, l in L
        if Bul[u, l] == 1 && !any(Cus[u, s] == 1 for s in Sl[l])
            @warn "UC $u exige sala do tipo $l, mas nenhuma sala desse tipo é compatível: modelo inviável."
        end
    end

    return (tu = tu, Ru = Ru, J = J, W = W, Cobre = Cobre, Cus = Cus,
            L = L, Sl = Sl, Bul = Bul,
            Ir  = gerarIr(v["hld"], v["hfd1"], D),
            Aup = gerarAup(v["up"], U, P),
            Aug = gerarAug(v["ug"], U, G))
end
