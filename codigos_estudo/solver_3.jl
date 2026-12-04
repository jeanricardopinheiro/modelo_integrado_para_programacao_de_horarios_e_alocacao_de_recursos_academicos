module Solver3

    using JuMP
    using Gurobi
    using ..Parametros          # struct ParametrosSolver3 (definida em estruturas.jl, no Main)

    const MOI = JuMP.MOI

    include("salvateste.jl")    # NÃO incluir pre_process.jl aqui: os dados já chegam prontos na struct

    # Restrições escritas exatamente como na "Formulação 3" (LaTeX). Nomes: R3_1 ... R3_17.
    function resolucao_modelo(par::ParametrosSolver3)

        (; P, U, G, S, L, D, H, T, Hd, Hdt, Nt, Qs, Vu, tu, Ru, J, Cobre,
           Cus, Bul, Sl, Ir, Aup, Aug) = par

        caminho_lp = "arquivos_lp/aloc_horarios_lp.lp"
        model = JuMP.Model(Gurobi.Optimizer)

        #=adicionando possibilidade de multiplas soluções=#
        set_attribute(model, "PoolSearchMode", 2) #foco em soluções distintas
        set_attribute(model, "PoolSolutions", 5)  #numero máximo de soluções distintas

        JuMP.set_silent(model)

        # ---------------------------------------------------------------
        # Variáveis de decisão
        # ---------------------------------------------------------------
        n_blocos   = maximum(length(r) for u in U for r in Ru[u])
        n_padroes  = maximum(length(Ru[u]) for u in U)
        existe_v(i, u, r, d, h) = haskey(J, (i, u, r, d)) && (h in J[(i, u, r, d)])

        @variable(model, q[u in U, r in eachindex(Ru[u])], Bin)           # q_ur
        @variable(model, y[u in U, h in H], Bin)                          # y_uh
        @variable(model, z[p in P, d in D, t in T], Bin)                  # z_pdt
        @variable(model, x[u in U, s in S, h in H], Bin)                  # x_ush
        # v_iurdh, só para h ∈ J_iurd
        @variable(model, v[i in 1:n_blocos, u in U, r in 1:n_padroes, d in D, h in H;
                           existe_v(i, u, r, d, h)], Bin)

        # ---------------------------------------------------------------
        # R3.1  Escolha de um padrão único por UC
        #       sum_{r ∈ R_u} q_ur = 1,                           ∀u ∈ U
        # ---------------------------------------------------------------
        @constraint(model, R3_1[u in U],
            sum(q[u, r] for r in eachindex(Ru[u])) == 1)

        # ---------------------------------------------------------------
        # R3.2  Alocação de todos os blocos do padrão escolhido
        #       sum_{d ∈ D} sum_{h ∈ J_iurd} v_iurdh = q_ur,      ∀i ∈ {1..m_ur}, ∀u, ∀r ∈ R_u
        # ---------------------------------------------------------------
        @constraint(model, R3_2[u in U, r in eachindex(Ru[u]), i in eachindex(Ru[u][r])],
            sum(v[i, u, r, d, h] for d in D for h in J[(i, u, r, d)]) == q[u, r])

        # ---------------------------------------------------------------
        # R3.3  Blocos distintos de uma mesma UC não ficam no mesmo dia
        #       sum_{i=1}^{m_ur} sum_{h ∈ J_iurd} v_iurdh <= q_ur, ∀u, ∀r ∈ R_u, ∀d ∈ D
        # ---------------------------------------------------------------
        @constraint(model, R3_3[u in U, d in D, r in eachindex(Ru[u])],
            sum(v[i, u, r, d, h] for i in eachindex(Ru[u][r]) for h in J[(i, u, r, d)]) <= q[u, r])

        # ---------------------------------------------------------------
        # R3.4  Ligação entre o início dos blocos e horários
        #       y_uj = sum_r sum_i sum_d sum_{h ∈ J_iurd} w_jdhiur * v_iurdh
        # No documento os quantificadores estão "∀r ∈ R_u, ∀h ∈ H", mas r é somado no lado direito
        # e o lado esquerdo é y_uj: o único sentido possível é ∀u ∈ U, ∀j ∈ H.
        # w_jdhiur = 1 <=> j ∈ W[(i,u,r,d,h)]; Cobre[(u,j)] lista os (i,r,d,h) com w = 1.
        # ---------------------------------------------------------------
        vazio = NTuple{4,Int}[]
        @constraint(model, R3_4[u in U, j in H],
            y[u, j] == sum(v[k[1], u, k[2], k[3], k[4]] for k in get(Cobre, (u, j), vazio)))

        # ---------------------------------------------------------------
        # R3.5  Respeitar o turno em que a UC é ofertada
        #       y_uh = 0,   ∀u ∈ U, ∀h ∉ H_{d t_u}   (h fora dos horários do turno t_u em todos os dias)
        # ---------------------------------------------------------------
        horarios_turno = Dict(u => Set(h for d in D for h in Hdt[d, tu[u]]) for u in U)
        @constraint(model, R3_5[u in U, h in H; !(h in horarios_turno[u])],
            y[u, h] == 0)

        # ---------------------------------------------------------------
        # R3.6  Sem sobreposição de aulas de uma turma
        #       sum_{u ∈ U} A_ug * y_uh <= 1,                     ∀g ∈ G, ∀h ∈ H
        # ---------------------------------------------------------------
        @constraint(model, R3_6[g in G, h in H],
            sum(Aug[u, g] * y[u, h] for u in U) <= 1)

        # ---------------------------------------------------------------
        # R3.7  Sem sobreposição de aulas de um professor
        #       sum_{u ∈ U} A_up * y_uh <= 1,                     ∀p ∈ P, ∀h ∈ H
        # ---------------------------------------------------------------
        @constraint(model, R3_7[p in P, h in H],
            sum(Aup[u, p] * y[u, h] for u in U) <= 1)

        # ---------------------------------------------------------------
        # R3.9  Carga horária máxima diária
        #       sum_{u ∈ U} A_up * sum_{h ∈ H_d} y_uh <= N_t * z_pdt,  ∀p, ∀d, ∀t
        # (como no documento: H_d, o dia inteiro)
        # ---------------------------------------------------------------
        @constraint(model, R3_9[p in P, d in D, t in T],
            sum(Aup[u, p] * y[u, h] for u in U for h in Hd[d]) <= Nt[t] * z[p, d, t])

        # ---------------------------------------------------------------
        # R3.10 Proíbe ativar o turno se não há aula
        #       z_pdt <= sum_{u ∈ U} A_up * sum_{h ∈ H_d} y_uh,   ∀p, ∀d, ∀t
        # (como no documento: H_d)
        # ---------------------------------------------------------------
        @constraint(model, R3_10[p in P, d in D, t in T],
            z[p, d, t] <= sum(Aup[u, p] * y[u, h] for u in U for h in Hd[d]))

        # ---------------------------------------------------------------
        # R3.11 No máximo dois turnos por dia
        #       sum_{t ∈ T} z_pdt <= 2,                           ∀p ∈ P, ∀d ∈ D
        # ---------------------------------------------------------------
        @constraint(model, R3_11[p in P, d in D],
            sum(z[p, d, t] for t in T) <= 2)

        # ---------------------------------------------------------------
        # R3.12 Descanso mínimo entre jornadas
        #       sum_u A_up y_{u h1} + sum_u A_up y_{u h2} <= 1,   ∀p ∈ P, ∀(h1,h2) ∈ I_r
        # (I_r = conjunto de pares Ir; o "r" do documento não é quantificado)
        # ---------------------------------------------------------------
        @constraint(model, R3_12[p in P, k in eachindex(Ir)],
            sum(Aup[u, p] * y[u, Ir[k][1]] for u in U) +
            sum(Aup[u, p] * y[u, Ir[k][2]] for u in U) <= 1)

        # ---------------------------------------------------------------
        # R3.13 Compatibilidade entre sala e UC
        #       x_ush <= C_us,                                    ∀u, ∀s, ∀h
        # ---------------------------------------------------------------
        @constraint(model, R3_13[u in U, s in S, h in H],
            x[u, s, h] <= Cus[u, s])

        # ---------------------------------------------------------------
        # R3.14 Compatibilidade entre capacidade da sala e turma
        #       x_ush = 0,   ∀u, ∀s, ∀h tal que Q_s <= V_u
        # (como no documento: "<=")
        # R3.15 é dada como ALTERNATIVA à R3.14 (C_us = 0 se Q_s <= V_u); não é usada junto. **alterado
        # ---------------------------------------------------------------
        @constraint(model, R3_14[u in U, s in S, h in H; Qs[s] < Vu[u]],
            x[u, s, h] == 0)

        # ---------------------------------------------------------------
        # R3.16 Alocação da sala conforme o tipo necessário para a UC
        #       sum_{s ∈ S_l} x_ush = B_ul * y_uh,                ∀u, ∀l ∈ L, ∀h
        # ---------------------------------------------------------------
        @constraint(model, R3_16[u in U, l in L, h in H],
            sum(x[u, s, h] for s in Sl[l]) == Bul[u, l] * y[u, h])

        # ---------------------------------------------------------------
        # R3.17 Exclusividade da sala
        #       sum_{u ∈ U} x_ush <= 1,                           ∀s ∈ S, ∀h ∈ H
        # ---------------------------------------------------------------
        @constraint(model, R3_17[s in S, h in H],
            sum(x[u, s, h] for u in U) <= 1)

        write_to_file(model, caminho_lp)

        JuMP.optimize!(model)

        status = JuMP.termination_status(model)

        if status == MOI.INFEASIBLE || status == MOI.INFEASIBLE_OR_UNBOUNDED
            # Acessa o ponteiro C do Gurobi diretamente
            grb_model = JuMP.unsafe_backend(model)

            # Executa o IIS e exporta o arquivo
            Gurobi.GRBcomputeIIS(grb_model)
            Gurobi.GRBwrite(grb_model, "modelo_inviavel.ilp")

            println("Arquivo 'modelo_inviavel.ilp' gerado com sucesso!")
        end

        num_solucoes = result_count(model)
        println("encontradas $num_solucoes soluções")

        primal = JuMP.primal_status(model)
        println("\nStatus da Solucao: ", status, " (primal: ", primal, ")")

        if primal == MOI.FEASIBLE_POINT
            salvaVariavel(x, U, S, H, y)
        end

        return status, primal, x, num_solucoes
    end

end
