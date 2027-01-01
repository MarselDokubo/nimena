// Applicant-friendly prompts derived from Addendum sections 4 and 5.
// Upload suggestions, not a standalone completeness or eligibility gate.
// Accepted internal records, verifiable references and alternatives remain available.
export type EvidencePrompt={criterion:string;label:string;applicability:"required"|"alternative"|"conditional"|"optional"};
const prompts:Record<string,Array<[string,string,EvidencePrompt["applicability"]]>>={
  "ST1": [
    [
      "enrolment",
      "Admission, enrolment or academic status evidence",
      "required"
    ]
  ],
  "ST2": [
    [
      "training",
      "Cadetship or training confirmation",
      "required"
    ]
  ],
  "ST3": [
    [
      "placement",
      "Attachment or supervised placement confirmation",
      "required"
    ]
  ],
  "GM1": [
    [
      "qualification",
      "Award certificate, transcript or institutional confirmation",
      "required"
    ]
  ],
  "GM2": [
    [
      "coc_evidence",
      "Engineering watchkeeper CoC or equivalent",
      "required"
    ],
    [
      "training",
      "Approved cadetship or workshop training",
      "alternative"
    ],
    [
      "service",
      "Relevant sea-service or supervised engineering evidence",
      "alternative"
    ]
  ],
  "GM3": [
    [
      "qualification",
      "Technical or vocational qualification",
      "required"
    ],
    [
      "practice_evidence",
      "Supervised practice and supervisor confirmation",
      "required"
    ]
  ],
  "AM1": [
    [
      "qualification",
      "Allied university degree evidence",
      "required"
    ],
    [
      "practice_evidence",
      "Relevant professional practice evidence",
      "required"
    ],
    [
      "cpd",
      "CPD or reference",
      "optional"
    ]
  ],
  "AM2": [
    [
      "qualification",
      "HND or equivalent qualification evidence",
      "required"
    ],
    [
      "practice_evidence",
      "Relevant practice evidence",
      "required"
    ],
    [
      "cpd",
      "CPD or reference",
      "optional"
    ]
  ],
  "AM3": [
    [
      "references",
      "Evidence supporting equivalent experience",
      "required"
    ],
    [
      "projects",
      "Technical outputs or projects",
      "conditional"
    ]
  ],
  "CM1": [
    [
      "standing_evidence",
      "Recognised Corporate membership and standing",
      "required"
    ],
    [
      "practice_evidence",
      "Relevant professional engagement",
      "required"
    ],
    [
      "cpd",
      "CPD evidence",
      "conditional"
    ]
  ],
  "CM2": [
    [
      "qualification",
      "Recognised qualification evidence",
      "required"
    ],
    [
      "practice_evidence",
      "Responsible post-qualification practice",
      "required"
    ],
    [
      "credit",
      "Postgraduate credit approval, if claimed",
      "conditional"
    ],
    [
      "cpd",
      "CPD evidence",
      "conditional"
    ]
  ],
  "CM3": [
    [
      "coc_evidence",
      "Senior CoC and watchkeeper qualification evidence",
      "required"
    ],
    [
      "service_evidence",
      "Sea and eligible shore-service evidence",
      "required"
    ],
    [
      "training_evidence",
      "STCW safety and ancillary training",
      "required"
    ],
    [
      "portfolio",
      "Professional competence portfolio",
      "required"
    ],
    [
      "cpd",
      "CPD evidence",
      "conditional"
    ]
  ],
  "CM4": [
    [
      "qualification",
      "Accepted qualification evidence",
      "required"
    ],
    [
      "practice_evidence",
      "Responsible practice evidence",
      "required"
    ],
    [
      "projects",
      "Projects, surveys or technical outputs",
      "conditional"
    ],
    [
      "cpd",
      "CPD evidence",
      "conditional"
    ]
  ],
  "CM5": [
    [
      "standing_evidence",
      "Recognised professional status and standing",
      "required"
    ],
    [
      "practice_evidence",
      "Responsible relevant practice",
      "required"
    ],
    [
      "cpd",
      "CPD evidence",
      "conditional"
    ]
  ],
  "F1": [
    [
      "qualifications",
      "Detailed CV and qualification evidence",
      "required"
    ],
    [
      "standing_evidence",
      "Membership and standing, where not internally available",
      "conditional"
    ],
    [
      "experience_evidence",
      "Verified experience evidence",
      "required"
    ],
    [
      "publications",
      "Publication citations and evidence",
      "required"
    ],
    [
      "agm",
      "AGM attendance, where not internally available",
      "conditional"
    ],
    [
      "contribution",
      "Institutional service and contribution evidence",
      "required"
    ]
  ],
  "individual": [
    [
      "evidence",
      "Written nomination, nominee profile and contribution evidence",
      "required"
    ],
    [
      "integrity",
      "Integrity or standing evidence",
      "conditional"
    ]
  ],
  "council": [
    [
      "evidence",
      "Formal collective motion, nomination package and contribution evidence",
      "required"
    ],
    [
      "integrity",
      "Integrity or standing evidence",
      "conditional"
    ]
  ]
};
export function evidencePrompts(route:string,fields:{field_key:string}[]):EvidencePrompt[]{
 return (prompts[route]||[]).filter(([criterion])=>fields.some(f=>f.field_key===criterion)).map(([criterion,label,applicability])=>({criterion,label,applicability}));
}
