using REPL.TerminalMenus

# ORDEM IMPORTA: a struct precisa existir antes de `using .Parametros`,
# e os solvers (que fazem `using ..Parametros`) vêm depois.
include("estruturas.jl")
using .Parametros

include("entrada.jl")      # já inclui pre_process.jl (uma única vez)
include("solver_1.jl")
include("solver_2.jl")
include("solver_3.jl")
include("saida.jl")

function main()
    println("Inicio do Programa")

    opcoes = ["solver1", "solver2", "solver3"]

    menu = RadioMenu(opcoes, pagesize = 3)

    # request devolve o ÍNDICE escolhido (1, 2, 3) ou -1 se cancelou, não o texto
    indice = request("Escolha um solver: ", menu)
    if indice == -1
        println("Seleção cancelada.")
        return
    end
    escolha = opcoes[indice]

    caminho = busca_de_arquivo()
    caminho === nothing && return

    parametros = ler_parametros(caminho, escolha)

    solver = if escolha == "solver1"
        Solver1.resolucao_modelo
    elseif escolha == "solver2"
        Solver2.resolucao_modelo
    else
        Solver3.resolucao_modelo
    end

    estado, primal, resultado, num_solucoes = solver(parametros)

    # D, Hd, G... agora vêm da struct (antes eram variáveis soltas que não existiam)
    for cont in 1:num_solucoes
        valor_atual = value.(resultado, result = cont)
        mostra_resultado(estado, primal, valor_atual, parametros.D, parametros.Hd,
                         parametros.G, parametros.Up, parametros.Ug, parametros.U,
                         parametros.S, parametros.P)
    end
end

main()
