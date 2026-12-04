using CSV
using DataFrames
using REPL.TerminalMenus
include("pre_process.jl")


function busca_de_arquivo()
    pasta = "planilhas_drive"

    # Verifica se a pasta existe
    if !isdir(pasta)
        error("A pasta '$pasta' não foi encontrada.")
    end

    # Lista apenas arquivos, não subpastas
    arquivos = filter(
        arquivo -> isfile(joinpath(pasta, arquivo)),
        readdir(pasta)
    )

    # Ordena os nomes alfabeticamente
    sort!(arquivos)

    # Verifica se existem arquivos disponíveis
    if isempty(arquivos)
        error("Nenhum arquivo encontrado na pasta '$pasta'.")
    end

    # Cria o menu interativo
    menu = RadioMenu(
        arquivos;
        pagesize = 10,
        charset = :unicode
    )

    # Exibe o menu e recebe a escolha
    escolha = request(
        "Selecione o arquivo com as setas e pressione Enter:",
        menu
    )

    # Trata o cancelamento
    if escolha == -1
        println("Seleção cancelada.")
        return nothing
    end

    # Monta o caminho completo
    caminho = joinpath(pasta, arquivos[escolha])

    println("Arquivo selecionado: ", arquivos[escolha])

    return caminho
end
#=function busca_de_arquivo()
    pasta = "planilhas_drive"
    if isdir(pasta)
        arquivos = readdir(pasta)
        println("Arquivos disponíveis na pasta '$pasta':")
        for arquivo in arquivos
            println(" - ", arquivo)
        end
        println("-" ^ 30)
    else
        println("A pasta '$pasta' não foi encontrada.")
        exit()
    end

    print("Digite o nome do arquivo para o modelo: ")
    nome_arquivo = readline()
    caminho = joinpath(pasta, nome_arquivo)
    if isfile(caminho)
        println("Arquivo encontrado!")
    else
        println("Arquivo não encontrado.")
        exit()
    end

    return caminho
end=#

function ler_parametros(caminho, escolha)
    dados = DataFrame(CSV.File(caminho))
    valores = Dict{String, Any}()

    for linha in eachrow(dados)

        nome = String(linha.NOME)
        tipo = String(linha.TIPO)
        valor = String(linha.VALOR)

        if tipo == "scalar"

            valores[nome] = parse(Int, valor)

        elseif tipo == "vector"

            valores[nome] = parse.(Int, split(valor))

        elseif tipo == "vector_in_vector"

            valores[nome] = [
                parse.(Int, split(parte))
                for parte in split(valor, ';')
            ]

        elseif tipo == "matrix_of_vector"

            linhas_str  = split(valor, ';')                       # cada linha = um dia
            n_linhas    = length(linhas_str)                      # D
            n_colunas   = length(split(linhas_str[1], ','))       # T (turnos)

            matriz = Matrix{Vector{Int}}(undef, n_linhas, n_colunas)

            for (d, linha_str) in enumerate(linhas_str)
                colunas_str = split(linha_str, ',')
                for (t, elemento) in enumerate(colunas_str)
                    matriz[d, t] = parse.(Int, split(elemento))
                end
            end

            valores[nome] = matriz

        elseif tipo == "patterns"

            # Padrões informados por UC. UCs separadas por ';', padrões por ',', blocos por espaço.
            # Ex.: "4,2 2,1 3;2,1 1;..."  -> UC1: [4] [2,2] [1,3] ; UC2: [2] [1,1] ; ...
            valores[nome] = [
                [parse.(Int, split(padrao)) for padrao in split(parte, ',')]
                for parte in split(valor, ';')
            ]

        else

            error("Tipo desconhecido: $tipo")
        end

    end

    println("\nLENDO DADOS - ENTRADA\n")
    for chave in sort(collect(keys(valores)))
        println(chave, " = ", valores[chave])
    end
    println("\n")

    # exige só o que o solver escolhido realmente usa
    obrigatorios = escolha == "solver3" ?
        ["p","u","g","s","d","h","t","hd","hdt","up","ug","ut","su","lmax","nt","vu","hu","qs","hld","hfd1","l","sl"] :
        ["p","u","g","s","d","h","t","gt","hd","hdt","up","ug","ut","su","lmax","nt","hld","hfd1","vu","qs","hu"]
    faltando = [k for k in obrigatorios if !haskey(valores, k)]
    isempty(faltando) || error("Faltam linhas na planilha de entrada: $(join(faltando, ", "))")

    validarEstrutura(valores)
    avisos = validarDados(valores)
    if !isempty(avisos)
        println("AVISOS SOBRE OS DADOS DE ENTRADA:")
        for a in avisos
            println("  - ", a)
        end
        println()
    end

    if escolha == "solver1" || escolha == "solver2"

        return ParametrosSolver1(
            P = valores["p"],     U = valores["u"],     G = valores["g"],
            S = valores["s"],     D = valores["d"],     H = valores["h"],
            T = valores["t"],     Gt = valores["gt"],   Hd = valores["hd"],
            Hdt = valores["hdt"], Up = valores["up"],   Ug = valores["ug"],
            Ut = valores["ut"],   Su = valores["su"],   Lmax = valores["lmax"],
            Nt = valores["nt"],   hld = valores["hld"], hfd1 = valores["hfd1"],
            Vu = valores["vu"],   Qs = valores["qs"],   Hu = valores["hu"],
        )

    elseif escolha == "solver3"

        pre = preprocessar(valores; bmax = get(valores, "bmax", 4))

        println("Padrões por UC: ", [length(r) for r in pre.Ru])
        println("Variáveis v: ", sum(length(inicios) for inicios in values(pre.J)), " (combinações bloco x dia x início)")

        return ParametrosSolver3(
            P = valores["p"],   U = valores["u"],   G = valores["g"],
            S = valores["s"],   L = pre.L,          D = valores["d"],
            H = valores["h"],   T = valores["t"],
            Up = valores["up"], Ug = valores["ug"], Ut = valores["ut"],
            Hd = valores["hd"], Hdt = valores["hdt"],
            Su = valores["su"], Lmax = valores["lmax"], Nt = valores["nt"],
            Vu = valores["vu"], Hu = valores["hu"], Qs = valores["qs"],
            tu = pre.tu,   Sl = pre.Sl,   Ru = pre.Ru,   J = pre.J,
            W = pre.W,     Cobre = pre.Cobre, Cus = pre.Cus, Bul = pre.Bul,
            Ir = pre.Ir,   Aup = pre.Aup, Aug = pre.Aug,
        )

    else

        error("Solver inválido: $escolha")

    end
end
