process ONSITE {
    tag "${meta.mzml_id}"
    label 'process_medium'
    label 'onsite'

    // onsite is published to GHCR on every release (immediately available on tag);
    // a single image serves Docker (native) and Singularity (via docker://).
    container "ghcr.io/bigbio/onsite:0.1.0"

    input:
    tuple val(meta), path(mzml_file), path(id_file)

    output:
    tuple val(meta), path("${prefix}_*.{idparquet,idXML,mzIdentML,mzid}"), emit: ptm_in_id_onsite
    path "versions.yml", emit: versions
    path "*.log", emit: log

    when:
    task.ext.when == null || task.ext.when

    script:
    def args = task.ext.args ?: ''
    prefix = task.ext.prefix ?: "${meta.mzml_id}"

    // Algorithm selection: lucxor (default), ascore, phosphors, or all (3-in-1 merged)
    def algorithm = params.onsite_algorithm ?: 'lucxor'

    // Common parameters for all algorithms
    def fragment_tolerance = params.onsite_fragment_tolerance ?: '0.05'
    def fragment_unit = params.onsite_fragment_error_units ?: 'Da'
    def compute_all_scores = params.onsite_compute_all_scores ? '--compute-all-scores' : ''

    // Set default value for add_decoys (can be overridden by setting params.onsite_add_decoys = false)
    def onsite_add_decoys = params.containsKey('onsite_add_decoys') ? params.onsite_add_decoys : true
    def add_decoys = onsite_add_decoys ? '--add-decoys' : ''
    def verbose = params.onsite_debug ? '--verbose' : ''

    def suffix = id_file.name.endsWith(".idparquet")
        ? "idparquet"
        : id_file.name.endsWith(".idXML")
            ? "idXML"
            : id_file.name.endsWith(".mzIdentML")
                ? "mzIdentML"
                : id_file.name.endsWith(".mzid")
                    ? "mzid" : "idparquet"

    // Build algorithm-specific command
    def algorithm_cmd = ''

    if (algorithm == 'ascore') {
        def optional_flags = [add_decoys, compute_all_scores, verbose, args].findAll { a -> a }.join(' \\\n            ')
        algorithm_cmd = """
        onsite ascore \\
            -in ${mzml_file} \\
            -id ${id_file} \\
            -out ${prefix}_ascore.${suffix} \\
            --fragment-mass-tolerance ${fragment_tolerance} \\
            --fragment-mass-unit ${fragment_unit} \\
            --threads ${task.cpus}${optional_flags ? ' \\\n            ' + optional_flags : ''}
        """
    }
    else if (algorithm == 'phosphors') {
        def optional_flags = [add_decoys, compute_all_scores, verbose, args].findAll { a -> a }.join(' \\\n            ')
        algorithm_cmd = """
        onsite phosphors \\
            -in ${mzml_file} \\
            -id ${id_file} \\
            -out ${prefix}_phosphors.${suffix} \\
            --fragment-mass-tolerance ${fragment_tolerance} \\
            --fragment-mass-unit ${fragment_unit} \\
            --threads ${task.cpus}${optional_flags ? ' \\\n            ' + optional_flags : ''}
        """
    }
    else if (algorithm == 'lucxor') {
        def fragment_method = params.onsite_fragment_method ?: 'CID'
        def min_mz = params.onsite_min_mz ?: '150.0'
        def max_charge = params.max_precursor_charge ?: '5'
        def max_peptide_len = params.max_peptide_length ?: '40'
        def max_num_perm = params.onsite_max_num_perm ?: '0'
        def modeling_threshold = params.onsite_modeling_score_threshold ?: '0.95'
        def scoring_threshold = params.onsite_scoring_threshold ?: '0.0'
        def min_num_psms = params.onsite_min_num_psms_model ?: '5'
        def disable_split_by_charge = params.onsite_disable_split_by_charge ? '--disable-split-by-charge' : ''

        def target_mods = params.onsite_target_modifications ? "--target-modifications '${params.onsite_target_modifications}'" : ''
        def neutral_losses = params.onsite_neutral_losses ? "--neutral-losses '${params.onsite_neutral_losses}'" : "--neutral-losses 'sty -H3PO4 -97.97690'"
        def decoy_mass = params.onsite_decoy_mass ? "--decoy-mass ${params.onsite_decoy_mass}" : '--decoy-mass 79.966331'
        def decoy_losses = params.onsite_decoy_neutral_losses ? "--decoy-neutral-losses '${params.onsite_decoy_neutral_losses}'" : ''

        def optional_flags = [
            target_mods,
            decoy_losses,
            add_decoys,
            disable_split_by_charge,
            compute_all_scores,
            verbose,
            args
        ].findAll { a -> a }.join(' \\\n            ')
        algorithm_cmd = """
        onsite lucxor \\
            -in ${mzml_file} \\
            -id ${id_file} \\
            -out ${prefix}_lucxor.${suffix} \\
            --fragment-method ${fragment_method} \\
            --fragment-mass-tolerance ${fragment_tolerance} \\
            --fragment-mass-unit ${fragment_unit} \\
            --min-mz ${min_mz} \\
            ${neutral_losses} \\
            ${decoy_mass} \\
            --max-charge-state ${max_charge} \\
            --max-peptide-length ${max_peptide_len} \\
            --max-num-perm ${max_num_perm} \\
            --modeling-score-threshold ${modeling_threshold} \\
            --scoring-threshold ${scoring_threshold} \\
            --min-num-psms-model ${min_num_psms} \\
            --threads ${task.cpus}${optional_flags ? ' \\\n            ' + optional_flags : ''}
        """
    }
    else if (algorithm == 'all') {
        def fragment_method = params.onsite_fragment_method ?: 'CID'
        def max_peptide_len = params.max_peptide_length ?: '40'
        def max_num_perm = params.onsite_max_num_perm ?: '0'
        def modeling_threshold = params.onsite_modeling_score_threshold ? "--modeling-score-threshold ${params.onsite_modeling_score_threshold}" : ''
        def min_num_psms = params.onsite_min_num_psms_model ?: '5'

        def optional_flags = [modeling_threshold, add_decoys, verbose, args].findAll { a -> a }.join(' \\\n            ')
        algorithm_cmd = """
        onsite all \\
            -in ${mzml_file} \\
            -id ${id_file} \\
            -out ${prefix}_all.${suffix} \\
            --fragment-method ${fragment_method} \\
            --fragment-mass-tolerance ${fragment_tolerance} \\
            --fragment-mass-unit ${fragment_unit} \\
            --max-peptide-length ${max_peptide_len} \\
            --max-num-perm ${max_num_perm} \\
            --min-num-psms-model ${min_num_psms} \\
            --threads ${task.cpus}${optional_flags ? ' \\\n            ' + optional_flags : ''}
        """
    }
    else {
        error("Unknown onsite algorithm: ${algorithm}. Supported algorithms: lucxor, ascore, phosphors, all")
    }

    """
    ${algorithm_cmd.trim()} 2>&1 | tee ${prefix}_${algorithm}.log

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        onsite: \$(onsite --version 2>&1 | head -n 1 | cut -d' ' -f2)
        algorithm: ${algorithm}
    END_VERSIONS
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.mzml_id}"
    def algorithm = params.onsite_algorithm ?: 'lucxor'
    def suffix = id_file.name.endsWith(".idparquet")
        ? "idparquet"
        : id_file.name.endsWith(".idXML")
            ? "idXML"
            : id_file.name.endsWith(".mzIdentML")
                ? "mzIdentML"
                : id_file.name.endsWith(".mzid")
                    ? "mzid" : "idparquet"
    """
    touch ${prefix}_${algorithm}.${suffix}
    touch ${prefix}_${algorithm}.log

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        onsite: \$(onsite --version 2>&1 | head -n 1 | cut -d' ' -f2)
        algorithm: ${algorithm}
    END_VERSIONS
    """
}
